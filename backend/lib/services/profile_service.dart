import 'package:uuid/uuid.dart';

import '../models/api_error.dart';
import '../models/profile_model.dart';
import '../models/user_model.dart';
import '../repositories/interfaces.dart';
import 'avatar_service.dart';
import 'keyed_lock.dart';
import 'profile_rules.dart';

/// Reading and editing the signed in user's own profile (MC-65, MC-66).
///
/// The user id always comes from the access token, so one user can never see or
/// change another user's profile.
class ProfileService {
  final UserRepository userRepository;
  final ProfileRepository profileRepository;
  final AvatarService avatarService;
  final Uuid _uuid;
  final DateTime Function() _clock;
  final KeyedLock _lock = KeyedLock();

  ProfileService({
    required this.userRepository,
    required this.profileRepository,
    required this.avatarService,
    Uuid? uuid,
    DateTime Function()? clock,
  })  : _uuid = uuid ?? const Uuid(),
        _clock = clock ?? (() => DateTime.now().toUtc());

  Future<Map<String, dynamic>> getProfile(String userId) async {
    final user = await _requireUser(userId);
    return _toJson(user, await _loadProfile(user));
  }

  /// Only the fields present in [changes] are modified.
  Future<Map<String, dynamic>> updateProfile(
    String userId,
    Map<String, dynamic> changes,
  ) {
    return _lock.synchronized(userId, () async {
      final user = await _requireUser(userId);
      final current = await _loadProfile(user);
      final errors = <String, String>{};

      String? text(String key) {
        final value = changes[key];
        if (value == null) {
          return null;
        }
        if (value is! String) {
          errors[key] = 'Giá trị không hợp lệ.';
          return null;
        }
        return value;
      }

      if (changes.containsKey('username') &&
          changes['username'] != user.username) {
        errors['username'] = 'Không thể đổi tên tài khoản.';
      }
      if (changes.containsKey('email') && changes['email'] != user.email) {
        errors['email'] = 'Không thể đổi email.';
      }

      var fullName = current.displayName;
      if (changes.containsKey('fullName')) {
        fullName = text('fullName')?.trim() ?? '';
        final problem = ProfileRules.checkFullName(fullName);
        if (problem != null) {
          errors['fullName'] = problem;
        }
      }
      final phone = changes.containsKey('phone')
          ? ProfileRules.normalizePhone(text('phone'), errors)
          : current.phone;
      final birthDate = changes.containsKey('birthDate')
          ? ProfileRules.normalizeBirthDate(text('birthDate'), _clock(), errors)
          : current.birthDate;
      final gender = changes.containsKey('gender')
          ? ProfileRules.normalizeGender(text('gender'), errors)
          : current.gender;

      final encoded = text('avatar') ?? '';
      if (errors.isNotEmpty) {
        throw ApiException(
          statusCode: 400,
          code: 'VALIDATION_ERROR',
          message: 'Thông tin hồ sơ chưa hợp lệ.',
          details: {'fields': errors},
        );
      }

      var avatarUrl = current.avatarUrl;
      if (encoded.isNotEmpty) {
        avatarUrl = await avatarService.store(avatarService.decode(encoded));
      }

      final updated = ProfileModel(
        id: current.id,
        userId: userId,
        displayName: fullName,
        avatarUrl: avatarUrl,
        elo: current.elo,
        wins: current.wins,
        losses: current.losses,
        draws: current.draws,
        phone: phone,
        birthDate: birthDate,
        gender: gender,
        updatedAt: _clock(),
      );
      await profileRepository.upsert(updated);
      if (avatarUrl != current.avatarUrl) {
        await avatarService.deleteByUrl(current.avatarUrl);
      }
      return _toJson(user, updated);
    });
  }

  Future<Map<String, dynamic>> uploadAvatar(String userId, String encoded) {
    if (encoded.trim().isEmpty) {
      throw const ApiException(
        statusCode: 400,
        code: 'VALIDATION_ERROR',
        message: 'Chưa chọn ảnh.',
        details: {
          'fields': {'avatar': 'Chưa chọn ảnh.'},
        },
      );
    }
    return updateProfile(userId, {'avatar': encoded});
  }

  Future<Map<String, dynamic>> removeAvatar(String userId) {
    return _lock.synchronized(userId, () async {
      final user = await _requireUser(userId);
      final current = await _loadProfile(user);
      final updated = ProfileModel(
        id: current.id,
        userId: userId,
        displayName: current.displayName,
        elo: current.elo,
        wins: current.wins,
        losses: current.losses,
        draws: current.draws,
        phone: current.phone,
        birthDate: current.birthDate,
        gender: current.gender,
        updatedAt: _clock(),
      );
      await profileRepository.upsert(updated);
      await avatarService.deleteByUrl(current.avatarUrl);
      return _toJson(user, updated);
    });
  }

  Future<UserModel> _requireUser(String userId) async {
    final user = await userRepository.findById(userId);
    if (user == null) {
      throw const ApiException(
        statusCode: 404,
        code: 'ACCOUNT_NOT_FOUND',
        message: 'Không tìm thấy tài khoản.',
      );
    }
    return user;
  }

  Future<ProfileModel> _loadProfile(UserModel user) async {
    return await profileRepository.findByUserId(user.id) ??
        ProfileModel(
          id: _uuid.v4(),
          userId: user.id,
          displayName: user.username,
          updatedAt: _clock(),
        );
  }

  Map<String, dynamic> _toJson(UserModel user, ProfileModel profile) {
    return {
      'username': user.username,
      'email': user.email,
      'fullName': profile.displayName,
      'phone': profile.phone,
      'birthDate': profile.birthDate,
      'gender': profile.gender,
      'avatarUrl': profile.avatarUrl ?? ProfileModel.defaultAvatarUrl,
    };
  }
}
