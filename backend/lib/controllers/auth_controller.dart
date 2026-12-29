import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../middlewares/auth_middleware.dart';
import '../middlewares/json_response.dart';
import '../services/auth_service.dart';
import '../services/registration_service.dart';

class AuthController {
  final AuthService authService;
  final RegistrationService? registrationService;

  const AuthController(this.authService, [this.registrationService]);

  Router get router {
    final router = Router();
    router.post('/login', _login);
    router.post('/refresh', _refresh);
    router.post('/logout', _logout);
    router.post('/forgot-password', _forgotPassword);
    router.post('/verify-otp', _verifyOtp);
    router.post('/reset-password', _resetPassword);
    final registration = registrationService;
    if (registration != null) {
      router.post(
        '/register',
        (Request request) => _register(registration, request),
      );
      router.post(
        '/activate',
        (Request request) => _activate(registration, request),
      );
      router.post(
        '/resend-otp',
        (Request request) => _resendOtp(registration, request),
      );
    }
    return router;
  }

  Future<Response> _register(
    RegistrationService registration,
    Request request,
  ) async {
    final result = await registration.register(await readJsonBody(request));
    return jsonCreated({
      'success': true,
      'email': result.email,
      'expiresAt': result.otpExpiresAt.toUtc().toIso8601String(),
    });
  }

  Future<Response> _activate(
    RegistrationService registration,
    Request request,
  ) async {
    final body = await readJsonBody(request);
    await registration.activate(
      email: (body['email'] ?? '').toString(),
      code: (body['code'] ?? '').toString(),
    );
    return jsonOk({'success': true});
  }

  Future<Response> _resendOtp(
    RegistrationService registration,
    Request request,
  ) async {
    final body = await readJsonBody(request);
    final otp = await registration.resendCode((body['email'] ?? '').toString());
    return jsonOk({
      'success': true,
      'expiresAt': otp.expiresAt.toUtc().toIso8601String(),
      'maxAttempts': otp.maxAttempts,
    });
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
