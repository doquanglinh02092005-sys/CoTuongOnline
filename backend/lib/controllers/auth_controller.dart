import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../middlewares/auth_middleware.dart';
import '../middlewares/json_response.dart';
import '../services/auth_service.dart';

class AuthController {
  final AuthService authService;

  const AuthController(this.authService);

  Router get router {
    final router = Router();
    router.post('/login', _login);
    router.post('/refresh', _refresh);
    router.post('/logout', _logout);
    router.post('/forgot-password', _forgotPassword);
    router.post('/verify-otp', _verifyOtp);
    router.post('/reset-password', _resetPassword);
    return router;
  }

  Future<Response> _login(Request request) async {
    final body = await readJsonBody(request);
    final identifier = (body['identifier'] ??
            body['username'] ??
            body['email'] ??
            '')
        .toString();
    final password = (body['password'] ?? '').toString();
    final deviceInfo = body['deviceInfo'] as String?;

    final result = await authService.login(
      identifier: identifier,
      password: password,
      deviceInfo: deviceInfo,
    );
    return jsonOk(result.toJson());
  }

  Future<Response> _refresh(Request request) async {
    final body = await readJsonBody(request);
    final refreshToken = (body['refreshToken'] ?? '').toString();
    final deviceInfo = body['deviceInfo'] as String?;

    final result = await authService.refreshToken(
      refreshToken: refreshToken,
      deviceInfo: deviceInfo,
    );
    return jsonOk(result.toJson());
  }

  Future<Response> _logout(Request request) async {
    final body = await readJsonBody(request);
    final refreshToken = body['refreshToken'] as String?;
    final accessToken = extractBearerToken(request);

    final revokedAt = await authService.logout(
      refreshToken: refreshToken,
      accessToken: accessToken,
    );
    return jsonOk({
      'success': true,
      'revokedAt': revokedAt.toIso8601String(),
    });
  }

  Future<Response> _forgotPassword(Request request) async {
    final body = await readJsonBody(request);
    final email = (body['email'] ?? '').toString();
    final otp = await authService.forgotPassword(email);
    return jsonOk({
      'success': true,
      'email': otp.email,
      'expiresAt': otp.expiresAt.toUtc().toIso8601String(),
      'maxAttempts': otp.maxAttempts,
    });
  }

  Future<Response> _verifyOtp(Request request) async {
    final body = await readJsonBody(request);
    final email = (body['email'] ?? '').toString();
    final otp = (body['otp'] ?? '').toString();
    final verified = await authService.verifyResetOtp(email: email, otp: otp);
    return jsonOk({
      'valid': true,
      'email': verified.email,
      'expiresAt': verified.expiresAt.toUtc().toIso8601String(),
    });
  }

  Future<Response> _resetPassword(Request request) async {
    final body = await readJsonBody(request);
    final email = (body['email'] ?? '').toString();
    final otp = (body['otp'] ?? '').toString();
    final newPassword = (body['newPassword'] ?? '').toString();

    await authService.resetPassword(
      email: email,
      otp: otp,
      newPassword: newPassword,
    );
    return jsonOk({
      'success': true,
      'message': 'Password has been reset successfully.',
    });
  }
}
