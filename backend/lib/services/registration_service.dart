import 'package:uuid/uuid.dart';

import '../models/api_error.dart';
import '../models/otp_model.dart';
import '../models/profile_model.dart';
import '../models/user_model.dart';
import '../repositories/interfaces.dart';
import 'avatar_service.dart';
import 'keyed_lock.dart';
import 'otp_service.dart';
import 'password_service.dart';
import 'profile_rules.dart';

class RegistrationResult {
  final String userId;
  final String email;
  final DateTime otpExpiresAt;

  const RegistrationResult({
    required this.userId,
    required this.email,
    required this.otpExpiresAt,
  });
}

/// Sign up and activation by email code (MC-7, MC-8, MC-49, MC-51).
class RegistrationService {
  static final RegExp _username = RegExp(r'^[A-Za-z0-9_]{6,30}$');
  static final RegExp _email = RegExp(
    r'^[A-Za-z0-9_%+\-]+(\.[A-Za-z0-9_%+\-]+)*@'
    r'([A-Za-z0-9]([A-Za-z0-9\-]*[A-Za-z0-9])?\.)+[A-Za-z]{2,}$',
  );
  static final RegExp _upper = RegExp(r'\p{Lu}', unicode: true);
  static final RegExp _lower = RegExp(r'\p{Ll}', unicode: true);
  static final RegExp _digit = RegExp(r'[0-9]');
  static final RegExp _special = RegExp(r'[^\p{L}\p{N}\s]', unicode: true);

  static const String _usernameTaken = 'Tên tài khoản đã tồn tại.';
  static const String _emailTaken = 'Email đã được sử dụng.';

  final UserRepository userRepository;
  final ProfileRepository profileRepository;
  final OtpService otpService;
  final PasswordService passwordService;
  final AvatarService avatarService;
  final Uuid _uuid;
  final DateTime Function() _clock;
  final KeyedLock _lock = KeyedLock();

  RegistrationService({
    required this.userRepository,
    required this.profileRepository,
    required this.otpService,
    required this.passwordService,
    required this.avatarService,
    Uuid? uuid,
    DateTime Function()? clock,
  })  : _uuid = uuid ?? const Uuid(),
        _clock = clock ?? (() => DateTime.now().toUtc());

  Future<RegistrationResult> register(Map<String, dynamic> input) async {
    String text(String key) {
      final value = input[key];
      return value is String ? value : '';
    }

    final username = text('username').trim();
    final email = text('email').trim().toLowerCase();
    final fullName = text('fullName').trim();
    final password = text('password');
    final errors = <String, String>{};

    if (!_username.hasMatch(username)) {
      errors['username'] =
          'Tên tài khoản 6–30 ký tự, chỉ gồm chữ không dấu, số và dấu gạch dưới.';
    }
    if (email.length > 254 || !_email.hasMatch(email)) {
      errors['email'] = 'Email không đúng định dạng.';
    }
    if (!_isStrongPassword(password)) {
      errors['password'] =
          'Mật khẩu 8–64 ký tự, có chữ hoa, chữ thường, chữ số và ký tự đặc biệt.';
    }
    if (text('confirmPassword') != password) {
      errors['confirmPassword'] = 'Mật khẩu xác nhận không khớp.';
    }
    final nameProblem = ProfileRules.checkFullName(fullName);
    if (nameProblem != null) {
      errors['fullName'] = nameProblem;
    }
    if (input['acceptedTerms'] != true) {
      errors['acceptedTerms'] = 'Bạn cần đồng ý với điều khoản sử dụng.';
    }
    final phone = ProfileRules.normalizePhone(text('phone'), errors);
    final birthDate =
        ProfileRules.normalizeBirthDate(text('birthDate'), _clock(), errors);
    final gender = ProfileRules.normalizeGender(text('gender'), errors);

    List<int>? avatarBytes;
    final encodedAvatar = text('avatar');
    if (encodedAvatar.isNotEmpty) {
      try {
        avatarBytes = avatarService.decode(encodedAvatar);
      } on ApiException catch (error) {
        errors['avatar'] = error.message;
      }
    }

    final duplicates = await _findDuplicates(
      errors.containsKey('username') ? null : username,
      errors.containsKey('email') ? null : email,
    );
    if (errors.isNotEmpty || duplicates.isNotEmpty) {
      throw _rejected({...errors, ...duplicates}, onlyTaken: errors.isEmpty);
    }

    final passwordHash = passwordService.hashPassword(password);
    final user = await _lock.synchronized('create-account', () async {
      // Checked again under the lock: two requests may both pass the first test.
      final taken = await _findDuplicates(username, email);
      if (taken.isNotEmpty) {
        throw _rejected(taken, onlyTaken: true);
      }
      final now = _clock();
      final created = UserModel(
        id: _uuid.v4(),
        username: username,
        email: email,
        passwordHash: passwordHash,
        status: UserStatus.deactive,
        createdAt: now,
        updatedAt: now,
      );
      if (!await userRepository.create(created)) {
        // Another server instance won the race; the unique index refused this.
        final raced = await _findDuplicates(username, email);
        throw _rejected(
          raced.isEmpty ? {'username': _usernameTaken} : raced,
          onlyTaken: true,
        );
      }
      return created;
    });

    final avatarUrl =
        avatarBytes == null ? null : await avatarService.store(avatarBytes);
    await profileRepository.upsert(
      ProfileModel(
        id: _uuid.v4(),
        userId: user.id,
        displayName: fullName,
        avatarUrl: avatarUrl,
        phone: phone,
        birthDate: birthDate,
        gender: gender,
        updatedAt: _clock(),
      ),
    );

    try {
      final otp = await otpService.issueActivationOtp(
        userId: user.id,
        email: email,
      );
      return RegistrationResult(
        userId: user.id,
        email: email,
        otpExpiresAt: otp.expiresAt,
      );
    } on ApiException catch (error) {
      if (error.code != 'EMAIL_SEND_FAILED') {
        rethrow;
      }
      // The account exists and stays inactive; the user can ask for a new code.
      throw ApiException(
        statusCode: error.statusCode,
        code: error.code,
        message: error.message,
        details: {'accountCreated': true, 'email': email},
      );
    }
  }

  Future<void> activate({required String email, required String code}) {
    final address = email.trim().toLowerCase();
    return _lock.synchronized(address, () async {
      final user = await _requireInactiveUser(address);
      final OtpModel otp;
      try {
        otp = await otpService.verifyOtp(
          rawEmail: address,
          rawCode: code,
          purpose: OtpPurpose.activation,
        );
      } on ApiException catch (error) {
        throw _translate(error);
      }
      await otpService.markOtpUsed(otp.id);
      await userRepository.activate(user.id, _clock());
    });
  }

  Future<OtpModel> resendCode(String email) {
    final address = email.trim().toLowerCase();
    return _lock.synchronized(address, () async {
      final user = await _requireInactiveUser(address);
      return otpService.issueActivationOtp(userId: user.id, email: address);
    });
  }

  Future<UserModel> _requireInactiveUser(String email) async {
    final user = await userRepository.findByEmail(email);
    if (user == null) {
      throw const ApiException(
        statusCode: 404,
        code: 'ACCOUNT_NOT_FOUND',
        message: 'Không tìm thấy tài khoản với email này.',
      );
    }
    if (user.isActive) {
      throw const ApiException(
        statusCode: 409,
        code: 'ALREADY_ACTIVATED',
        message: 'Tài khoản đã được kích hoạt. Bạn có thể đăng nhập.',
      );
    }
    return user;
  }

  Future<Map<String, String>> _findDuplicates(
    String? username,
    String? email,
  ) async {
    final taken = <String, String>{};
    if (username != null &&
        await userRepository.findByUsernameIgnoreCase(username) != null) {
      taken['username'] = _usernameTaken;
    }
    if (email != null && await userRepository.findByEmail(email) != null) {
      taken['email'] = _emailTaken;
    }
    return taken;
  }

  static bool _isStrongPassword(String password) {
    return password.length >= 8 &&
        password.length <= 64 &&
        _upper.hasMatch(password) &&
        _lower.hasMatch(password) &&
        _digit.hasMatch(password) &&
        _special.hasMatch(password);
  }

  static ApiException _rejected(
    Map<String, String> fields, {
    required bool onlyTaken,
  }) {
    return ApiException(
      statusCode: onlyTaken ? 409 : 400,
      code: onlyTaken ? 'ACCOUNT_EXISTS' : 'VALIDATION_ERROR',
      message: 'Thông tin đăng ký chưa hợp lệ.',
      details: {'fields': fields},
    );
  }

  static ApiException _translate(ApiException error) {
    final remaining = error.details?['remainingAttempts'];
    final message = switch (error.code) {
      'VALIDATION_ERROR' => 'Vui lòng nhập mã OTP gồm 6 chữ số.',
      'OTP_NOT_FOUND' => 'Chưa có mã xác thực. Vui lòng bấm Gửi lại mã.',
      'OTP_ALREADY_USED' => 'Mã này đã được dùng. Vui lòng bấm Gửi lại mã.',
      'OTP_MAX_ATTEMPTS_EXCEEDED' =>
        'Bạn đã nhập sai quá 5 lần. Vui lòng bấm Gửi lại mã.',
      'OTP_EXPIRED' => 'Mã đã hết hạn. Vui lòng bấm Gửi lại mã.',
      'OTP_INVALID' => remaining == null
          ? 'Mã OTP không đúng.'
          : 'Mã OTP không đúng. Bạn còn $remaining lần thử.',
      _ => error.message,
    };
    return ApiException(
      statusCode: error.statusCode,
      code: error.code,
      message: message,
      details: error.details,
    );
  }
}
