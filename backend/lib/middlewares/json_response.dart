import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../models/api_error.dart';

const Map<String, String> _jsonHeaders = {
  'content-type': 'application/json; charset=utf-8',
};

Response jsonResponse(
  int statusCode,
  Object body, {
  Map<String, String>? headers,
}) {
  return Response(
    statusCode,
    body: jsonEncode(body),
    headers: {
      ..._jsonHeaders,
      ...?headers,
    },
  );
}

Response jsonOk(Object body) => jsonResponse(200, body);

Response jsonCreated(Object body) => jsonResponse(201, body);

Future<Map<String, dynamic>> readJsonBody(Request request) async {
  final raw = await request.readAsString();
  if (raw.trim().isEmpty) {
    return <String, dynamic>{};
  }
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) {
      return decoded;
    }
    throw const ApiException(
      statusCode: 400,
      code: 'VALIDATION_ERROR',
      message: 'Request body must be a JSON object.',
    );
  } on ApiException {
    rethrow;
  } catch (_) {
    throw const ApiException(
      statusCode: 400,
      code: 'VALIDATION_ERROR',
      message: 'Request body contains invalid JSON.',
    );
  }
}
