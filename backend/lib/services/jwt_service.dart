import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';
import 'package:uuid/uuid.dart';

import '../models/api_error.dart';
import '../models/user_model.dart';

class AuthenticatedUser {
  final String userId;
  final String username;
  final UserStatus status;

  const AuthenticatedUser({
    required this.userId,
    required this.username,
    required this.status,
  });
}

class TokenPair {
  final String accessToken;
  final String refreshToken;
  final int expiresInSeconds;
  final DateTime refreshExpiresAt;

  const TokenPair({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresInSeconds,
    required this.refreshExpiresAt,
  });
}

class JwtService {
  final String accessSecret;
  final String refreshSecret;
  final Duration accessTtl;
  final Duration refreshTtl;
  final Uuid _uuid;
  final DateTime Function() _clock;

  JwtService({
    required this.accessSecret,
    required this.refreshSecret,
    this.accessTtl = const Duration(minutes: 15),
    this.refreshTtl = const Duration(days: 7),
    Uuid? uuid,
    DateTime Function()? clock,
  })  : _uuid = uuid ?? const Uuid(),
        _clock = clock ?? (() => DateTime.now().toUtc());

  String issueAccessToken(UserModel user) {
    final jwt = JWT(
      {
        'sub': user.id,
        'username': user.username,
        'status': user.status.value,
        'type': 'access',
      },
      jwtId: _uuid.v4(),
    );
    return jwt.sign(
      SecretKey(accessSecret),
      algorithm: JWTAlgorithm.HS256,
      expiresIn: accessTtl,
    );
  }

  String issueRefreshToken(UserModel user) {
    final jwt = JWT(
      {
        'sub': user.id,
        'username': user.username,
        'status': user.status.value,
        'type': 'refresh',
      },
      jwtId: _uuid.v4(),
    );
    return jwt.sign(
      SecretKey(refreshSecret),
      algorithm: JWTAlgorithm.HS256,
      expiresIn: refreshTtl,
    );
  }

  TokenPair issueTokenPair(UserModel user) {
    final now = _clock();
    return TokenPair(
      accessToken: issueAccessToken(user),
      refreshToken: issueRefreshToken(user),
      expiresInSeconds: accessTtl.inSeconds,
      refreshExpiresAt: now.add(refreshTtl),
    );
  }

  AuthenticatedUser verifyAccessToken(String token) {
    return _verifyToken(
      token: token,
      secret: accessSecret,
      expectedType: 'access',
      expiredCode: 'TOKEN_EXPIRED',
      invalidCode: 'TOKEN_INVALID',
    );
  }

  AuthenticatedUser verifyRefreshToken(String token) {
    return _verifyToken(
      token: token,
      secret: refreshSecret,
      expectedType: 'refresh',
      expiredCode: 'REFRESH_TOKEN_EXPIRED',
      invalidCode: 'REFRESH_TOKEN_INVALID',
    );
  }

  AuthenticatedUser _verifyToken({
    required String token,
    required String secret,
    required String expectedType,
    required String expiredCode,
    required String invalidCode,
  }) {
    try {
      final verified = JWT.verify(token, SecretKey(secret));
      final payload = verified.payload;
      if (payload is! Map) {
        throw ApiException(
          statusCode: 401,
          code: invalidCode,
          message: 'Token payload is malformed.',
        );
      }
      final tokenType = payload['type'] as String?;
      final sub = payload['sub'] as String?;
      final username = payload['username'] as String?;
      final statusRaw = payload['status'] as String?;
      if (tokenType != expectedType ||
          sub == null ||
          sub.isEmpty ||
          username == null ||
          statusRaw == null) {
        throw ApiException(
          statusCode: 401,
          code: invalidCode,
          message: 'Token claims are invalid.',
        );
      }
      return AuthenticatedUser(
        userId: sub,
        username: username,
        status: UserStatus.fromValue(statusRaw),
      );
    } on ApiException {
      rethrow;
    } on JWTExpiredException {
      throw ApiException(
        statusCode: 401,
        code: expiredCode,
        message: 'Token has expired.',
      );
    } catch (_) {
      throw ApiException(
        statusCode: 401,
        code: invalidCode,
        message: 'Token signature or format is invalid.',
      );
    }
  }
}
