import 'package:shelf/shelf.dart';

import '../models/api_error.dart';
import '../services/jwt_service.dart';

const String authUserContextKey = 'authUser';

String? extractBearerToken(Request request) {
  final header = request.headers['authorization'];
  if (header == null || header.trim().isEmpty) {
    return null;
  }
  final parts = header.trim().split(RegExp(r'\s+'));
  if (parts.length == 2 && parts[0].toLowerCase() == 'bearer') {
    return parts[1].trim();
  }
  return null;
}

String? extractWebSocketToken(Request request) {
  final queryToken = request.url.queryParameters['token']?.trim();
  if (queryToken != null && queryToken.isNotEmpty) {
    return queryToken;
  }
  return extractBearerToken(request);
}

AuthenticatedUser requireAuthenticatedUser(Request request) {
  final user = request.context[authUserContextKey];
  if (user is! AuthenticatedUser) {
    throw const ApiException(
      statusCode: 401,
      code: 'UNAUTHORIZED',
      message: 'Authentication required.',
    );
  }
  return user;
}

Middleware jwtAuthMiddleware(JwtService jwtService) {
  return (Handler innerHandler) {
    return (Request request) async {
      final token = extractBearerToken(request);
      if (token == null || token.isEmpty) {
        throw const ApiException(
          statusCode: 401,
          code: 'UNAUTHORIZED',
          message: 'Missing Authorization Bearer token.',
        );
      }
      final authUser = jwtService.verifyAccessToken(token);
      final updatedRequest = request.change(
        context: {authUserContextKey: authUser},
      );
      return innerHandler(updatedRequest);
    };
  };
}
