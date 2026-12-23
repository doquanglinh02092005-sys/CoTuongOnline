import 'package:uuid/uuid.dart';

import '../models/api_error.dart';
import '../models/otp_model.dart';
import '../models/profile_model.dart';
import '../models/refresh_token_model.dart';
import '../models/user_model.dart';
import '../repositories/interfaces.dart';
import 'jwt_service.dart';
import 'otp_service.dart';
import 'password_service.dart';

class LoginResult {
  final String accessToken;
  final String refreshToken;
  final int expiresIn;
  final UserModel user;
  final ProfileModel? profile;

  const LoginResult({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresIn,
    required this.user,
    this.profile,
  });

  Map<String, dynamic> toJson() {
    return {
      'accessToken': accessToken,
      'refreshToken': refreshToken,
      'expiresIn': expiresIn,
      'user': user.toPublicJson(),
      'profile': profile?.toJson(),
    };
  }
}

class RefreshResult {
  final String accessToken;
  final String refreshToken;
  final int expiresIn;

  const RefreshResult({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresIn,
  });

  Map<String, dynamic> toJson() {
    return {
      'accessToken': accessToken,
      'refreshToken': refreshToken,
      'expiresIn': expiresIn,
    };
  }
}

class AuthService {
  final UserRepository userRepository;
  final ProfileRepository profileRepository;
  final RefreshTokenRepository refreshTokenRepository;
  final PasswordService passwordService;
  final JwtService jwtService;
  final OtpService otpService;
  final Uuid _uuid;
  final DateTime Function() _clock;

  AuthService({
    required this.userRepository,
    required this.profileRepository,
    required this.refreshTokenRepository,
    required this.passwordService,
    required this.jwtService,
    required this.otpService,
    Uuid? uuid,
    DateTime Function()? clock,
  })  : _uuid = uuid ?? const Uuid(),
        _clock = clock ?? (() => DateTime.now().toUtc());

  Future<LoginResult> login({
    required String identifier,
    required String password,
    String? deviceInfo,
  }) async {
    final trimmedIdentifier = identifier.trim();
    if (trimmedIdentifier.isEmpty || password.isEmpty) {
      throw const ApiException(
        statusCode: 400,
        code: 'VALIDATION_ERROR',
        message: 'Identifier and password are required.',
      );
    }

    final user = await userRepository.findByUsernameOrEmail(trimmedIdentifier);
    if (user == null ||
        !passwordService.verifyPassword(password, user.passwordHash)) {
      throw const ApiException(
        statusCode: 401,
        code: 'INVALID_CREDENTIALS',
        message: 'Invalid username/email or password.',
      );
    }

    if (!user.isActive) {
      throw const ApiException(
        statusCode: 403,
        code: 'ACCOUNT_NOT_ACTIVATED',
        message: 'Account must be activated before logging in.',
      );
    }

    final tokenPair = jwtService.issueTokenPair(user);
    final now = _clock();
    await refreshTokenRepository.create(
      RefreshTokenModel(
        id: _uuid.v4(),
        userId: user.id,
        tokenHash: passwordService.sha256Hex(tokenPair.refreshToken),
        deviceInfo: deviceInfo,
        expiresAt: tokenPair.refreshExpiresAt,
        createdAt: now,
      ),
    );

    final profile = await profileRepository.findByUserId(user.id);
    return LoginResult(
      accessToken: tokenPair.accessToken,
      refreshToken: tokenPair.refreshToken,
      expiresIn: tokenPair.expiresInSeconds,
      user: user,
      profile: profile,
    );
  }

  Future<RefreshResult> refreshToken({
    required String refreshToken,
    String? deviceInfo,
  }) async {
    final trimmed = refreshToken.trim();
    if (trimmed.isEmpty) {
      throw const ApiException(
        statusCode: 400,
        code: 'VALIDATION_ERROR',
        message: 'Refresh token is required.',
      );
    }

    final claims = jwtService.verifyRefreshToken(trimmed);
    final tokenHash = passwordService.sha256Hex(trimmed);
    final stored = await refreshTokenRepository.findByTokenHash(tokenHash);
    if (stored == null) {
      throw const ApiException(
        statusCode: 401,
        code: 'REFRESH_TOKEN_INVALID',
        message: 'Refresh token is not recognized.',
      );
    }

    if (stored.isRevoked) {
      throw const ApiException(
        statusCode: 401,
        code: 'REFRESH_TOKEN_REVOKED',
        message: 'Refresh token has been revoked.',
      );
    }

    final now = _clock();
    if (stored.isExpiredAt(now)) {
      throw const ApiException(
        statusCode: 401,
        code: 'REFRESH_TOKEN_EXPIRED',
        message: 'Refresh token has expired.',
      );
    }

    final user = await userRepository.findById(claims.userId);
    if (user == null) {
      throw const ApiException(
        statusCode: 401,
        code: 'REFRESH_TOKEN_INVALID',
        message: 'Associated user account no longer exists.',
      );
    }
    if (!user.isActive) {
      throw const ApiException(
        statusCode: 403,
        code: 'ACCOUNT_NOT_ACTIVATED',
        message: 'Account is not active.',
      );
    }

    await refreshTokenRepository.revokeById(stored.id, now);

    final nextPair = jwtService.issueTokenPair(user);
    await refreshTokenRepository.create(
      RefreshTokenModel(
        id: _uuid.v4(),
        userId: user.id,
        tokenHash: passwordService.sha256Hex(nextPair.refreshToken),
        deviceInfo: deviceInfo ?? stored.deviceInfo,
        expiresAt: nextPair.refreshExpiresAt,
        createdAt: now,
      ),
    );

    return RefreshResult(
      accessToken: nextPair.accessToken,
      refreshToken: nextPair.refreshToken,
      expiresIn: nextPair.expiresInSeconds,
    );
  }

  Future<DateTime> logout({
    String? refreshToken,
    String? accessToken,
  }) async {
    final now = _clock();
    final trimmedRefresh = refreshToken?.trim() ?? '';
    final trimmedAccess = accessToken?.trim() ?? '';

    if (trimmedRefresh.isNotEmpty) {
      jwtService.verifyRefreshToken(trimmedRefresh);
      final tokenHash = passwordService.sha256Hex(trimmedRefresh);
      final stored = await refreshTokenRepository.findByTokenHash(tokenHash);
      if (stored == null) {
        throw const ApiException(
          statusCode: 401,
          code: 'REFRESH_TOKEN_INVALID',
          message: 'Refresh token not found.',
        );
      }
      if (!stored.isRevoked) {
        await refreshTokenRepository.revokeById(stored.id, now);
      }
      return now;
    }

    if (trimmedAccess.isNotEmpty) {
      final authUser = jwtService.verifyAccessToken(trimmedAccess);
      await refreshTokenRepository.revokeAllByUserId(authUser.userId, now);
      return now;
    }

    throw const ApiException(
      statusCode: 401,
      code: 'UNAUTHORIZED',
      message: 'Valid access token or refresh token is required to logout.',
    );
  }

  Future<OtpModel> forgotPassword(String email) async {
    final issued = await otpService.issueResetPasswordOtp(email);
    return issued.otp;
  }

  Future<OtpModel> verifyResetOtp({
    required String email,
    required String otp,
  }) {
    return otpService.verifyOtp(
      rawEmail: email,
      rawCode: otp,
      purpose: OtpPurpose.resetPassword,
    );
  }

  Future<void> resetPassword({
    required String email,
    required String otp,
    required String newPassword,
  }) async {
    if (newPassword.length < 6) {
      throw const ApiException(
        statusCode: 400,
        code: 'VALIDATION_ERROR',
        message: 'New password must be at least 6 characters long.',
      );
    }

    final verifiedOtp = await otpService.verifyOtp(
      rawEmail: email,
      rawCode: otp,
      purpose: OtpPurpose.resetPassword,
    );

    final now = _clock();
    final nextHash = passwordService.hashPassword(newPassword);
    await otpService.markOtpUsed(verifiedOtp.id);
    await userRepository.updatePasswordHash(verifiedOtp.userId, nextHash, now);
    await refreshTokenRepository.revokeAllByUserId(verifiedOtp.userId, now);
  }
}
