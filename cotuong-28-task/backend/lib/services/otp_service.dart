import 'dart:math';

import 'package:uuid/uuid.dart';

import '../models/api_error.dart';
import '../models/otp_model.dart';
import '../repositories/interfaces.dart';
import 'otp_delivery_service.dart';
import 'password_service.dart';

class OtpIssueResult {
  final OtpModel otp;
  final String plainCode;

  const OtpIssueResult({
    required this.otp,
    required this.plainCode,
  });
}

class OtpService {
  final UserRepository userRepository;
  final OtpRepository otpRepository;
  final PasswordService passwordService;
  final OtpDeliveryService deliveryService;
  final Duration otpTtl;
  final int maxAttempts;
  final Duration resendCooldown;
  final Uuid _uuid;
  final DateTime Function() _clock;
  final Random _random;

  OtpService({
    required this.userRepository,
    required this.otpRepository,
    required this.passwordService,
    required this.deliveryService,
    this.otpTtl = const Duration(minutes: 5),
    this.maxAttempts = 5,
    this.resendCooldown = const Duration(seconds: 60),
    Uuid? uuid,
    DateTime Function()? clock,
    Random? random,
  })  : _uuid = uuid ?? const Uuid(),
        _clock = clock ?? (() => DateTime.now().toUtc()),
        _random = random ?? Random.secure();

  Future<OtpIssueResult> issueResetPasswordOtp(String rawEmail) async {
    final email = rawEmail.trim().toLowerCase();
    if (!_isValidEmail(email)) {
      throw const ApiException(
        statusCode: 400,
        code: 'VALIDATION_ERROR',
        message: 'A valid email address is required.',
      );
    }

    final user = await userRepository.findByEmail(email);
    if (user == null) {
      throw const ApiException(
        statusCode: 404,
        code: 'ACCOUNT_NOT_FOUND',
        message: 'No account found for the specified email.',
      );
    }

    await otpRepository.invalidateActiveByUserAndPurpose(
      user.id,
      OtpPurpose.resetPassword,
    );

    final now = _clock();
    final code = _generateSixDigitCode();
    final expiresAt = now.add(otpTtl);

    final created = await otpRepository.create(
      OtpModel(
        id: _uuid.v4(),
        userId: user.id,
        email: email,
        codeHash: _hashOtp(user.id, OtpPurpose.resetPassword, code),
        purpose: OtpPurpose.resetPassword,
        failedAttempts: 0,
        maxAttempts: maxAttempts,
        isUsed: false,
        isLocked: false,
        expiresAt: expiresAt,
        createdAt: now,
      ),
    );

    await deliveryService.deliverOtp(
      email: email,
      code: code,
      purpose: OtpPurpose.resetPassword,
      expiresAt: expiresAt,
    );

    return OtpIssueResult(otp: created, plainCode: code);
  }

  /// Sends an account activation code (MC-50, MC-51).
  ///
  /// The previous code stops working only after the new one has been delivered,
  /// so a failed delivery never leaves the user without a usable code.
  Future<OtpModel> issueActivationOtp({
    required String userId,
    required String email,
  }) async {
    const purpose = OtpPurpose.activation;
    final now = _clock();
    final latest =
        await otpRepository.findLatestByEmailAndPurpose(email, purpose);
    if (latest != null && latest.userId == userId) {
      final remaining = resendCooldown - now.difference(latest.createdAt);
      if (remaining > Duration.zero) {
        final seconds = (remaining.inMilliseconds / 1000).ceil();
        throw ApiException(
          statusCode: 429,
          code: 'OTP_RESEND_TOO_SOON',
          message: 'Vui lòng đợi $seconds giây rồi gửi lại.',
          details: {'retryAfterSeconds': seconds},
        );
      }
    }

    final code = _generateSixDigitCode();
    final expiresAt = now.add(otpTtl);
    try {
      await deliveryService.deliverOtp(
        email: email,
        code: code,
        purpose: purpose,
        expiresAt: expiresAt,
      );
    } catch (_) {
      throw const ApiException(
        statusCode: 502,
        code: 'EMAIL_SEND_FAILED',
        message: 'Không gửi được email. Vui lòng bấm Gửi lại mã.',
      );
    }

    await otpRepository.invalidateActiveByUserAndPurpose(userId, purpose);
    return otpRepository.create(
      OtpModel(
        id: _uuid.v4(),
        userId: userId,
        email: email,
        codeHash: _hashOtp(userId, purpose, code),
        purpose: purpose,
        maxAttempts: maxAttempts,
        expiresAt: expiresAt,
        createdAt: now,
      ),
    );
  }

  Future<OtpModel> verifyOtp({
    required String rawEmail,
    required String rawCode,
    OtpPurpose purpose = OtpPurpose.resetPassword,
  }) async {
    final email = rawEmail.trim().toLowerCase();
    final code = rawCode.trim();

    if (!_isValidEmail(email) || !RegExp(r'^\d{6}$').hasMatch(code)) {
      throw const ApiException(
        statusCode: 400,
        code: 'VALIDATION_ERROR',
        message: 'Email and 6-digit OTP code are required.',
      );
    }

    final otp = await otpRepository.findLatestByEmailAndPurpose(email, purpose);
    if (otp == null) {
      throw const ApiException(
        statusCode: 400,
        code: 'OTP_NOT_FOUND',
        message: 'No OTP request found for this email.',
      );
    }

    if (otp.isUsed) {
      throw const ApiException(
        statusCode: 400,
        code: 'OTP_ALREADY_USED',
        message: 'This OTP has already been used.',
      );
    }

    if (otp.isLocked || otp.failedAttempts >= otp.maxAttempts) {
      throw const ApiException(
        statusCode: 429,
        code: 'OTP_MAX_ATTEMPTS_EXCEEDED',
        message: 'Maximum OTP verification attempts exceeded.',
      );
    }

    final now = _clock();
    if (!otp.expiresAt.isAfter(now)) {
      throw const ApiException(
        statusCode: 400,
        code: 'OTP_EXPIRED',
        message: 'This OTP has expired.',
      );
    }

    final expectedHash = _hashOtp(otp.userId, purpose, code);
    if (expectedHash != otp.codeHash) {
      final nextAttempts = otp.failedAttempts + 1;
      final shouldLock = nextAttempts >= otp.maxAttempts;
      await otpRepository.incrementFailedAttempts(otp.id, lock: shouldLock);
      if (shouldLock) {
        throw const ApiException(
          statusCode: 429,
          code: 'OTP_MAX_ATTEMPTS_EXCEEDED',
          message: 'Maximum OTP verification attempts exceeded.',
        );
      }
      throw ApiException(
        statusCode: 400,
        code: 'OTP_INVALID',
        message: 'Invalid OTP code.',
        details: {'remainingAttempts': otp.maxAttempts - nextAttempts},
      );
    }

    return otp;
  }

  Future<void> markOtpUsed(String otpId) {
    return otpRepository.markUsed(otpId);
  }

  String _generateSixDigitCode() {
    return _random.nextInt(1000000).toString().padLeft(6, '0');
  }

  String _hashOtp(String userId, OtpPurpose purpose, String code) {
    return passwordService.sha256Hex('$userId:${purpose.value}:$code');
  }

  bool _isValidEmail(String email) {
    return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email);
  }
}
