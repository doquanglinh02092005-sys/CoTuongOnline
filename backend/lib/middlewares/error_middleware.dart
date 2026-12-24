import 'package:shelf/shelf.dart';

import '../models/api_error.dart';
import 'json_response.dart';

Middleware jsonErrorMiddleware() {
  return (Handler innerHandler) {
    return (Request request) async {
      try {
        return await innerHandler(request);
      } on ApiException catch (error) {
        return jsonResponse(error.statusCode, error.toJson());
      } on FormatException catch (error) {
        return jsonResponse(
          400,
          ApiException(
            statusCode: 400,
            code: 'VALIDATION_ERROR',
            message: error.message,
          ).toJson(),
        );
      } catch (error) {
        return jsonResponse(
          500,
          const ApiException(
            statusCode: 500,
            code: 'INTERNAL_ERROR',
            message: 'An unexpected internal error occurred.',
          ).toJson(),
        );
      }
    };
  };
}
