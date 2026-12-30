// Máy chủ giả để thử realtime giữa 2 tài khoản khi chưa có Backend.
//
//   dart run tool/mock_server.dart
//   flutter run -d chrome --dart-define=API_URL=http://localhost:5080
//
// Tài khoản có sẵn: linh / 123456 và banbe / 123456. Mã OTP luôn là 123456.
// Dữ liệu nằm trong bộ nhớ, tắt là mất.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:co_tuong/demo/demo_server.dart';
import 'package:co_tuong/services/auth_api.dart';

/// Nói đủ phần giao thức SignalR (JSON qua WebSocket) mà app cần.
class MockServer {
  static const _end = '\x1e';

  final DemoServer demo;
  final HttpServer _http;
  final _sockets = <WebSocket>{};

  MockServer._(this.demo, this._http) {
    _http.listen(_handle);
  }

  static Future<MockServer> start({int port = 5080, DemoServer? demo}) async {
    final http = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    return MockServer._(demo ?? DemoServer(), http);
  }

  String get url => 'http://localhost:${_http.port}';

  /// Cắt mọi kết nối đang mở, để thử tính năng kết nối lại.
  void dropConnections() {
    final open = _sockets.toList();
    _sockets.clear();
    for (final s in open) {
      s.close(WebSocketStatus.goingAway);
    }
  }

  Future<void> close() async {
    dropConnections();
    demo.dispose();
    await _http.close(force: true);
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    response.headers
      ..set(
        'Access-Control-Allow-Origin',
        request.headers.value('origin') ?? '*',
      )
      ..set('Access-Control-Allow-Credentials', 'true')
      ..set('Access-Control-Allow-Methods', 'GET, POST, PUT, OPTIONS')
      ..set(
        'Access-Control-Allow-Headers',
        request.headers.value('access-control-request-headers') ?? '*',
      );
    final path = request.uri.path;

    if (WebSocketTransformer.isUpgradeRequest(request)) {
      // Trình duyệt gửi token trên URL, bản mobile/desktop gửi trong header.
      final user = demo.userOfToken(
        request.uri.queryParameters['access_token'] ?? _bearer(request),
      );
      if (user == null) {
        response.statusCode = HttpStatus.unauthorized;
        await response.close();
        return;
      }
      _serveHub(user, await WebSocketTransformer.upgrade(request));
      return;
    }

    if (request.method == 'OPTIONS') {
      response.statusCode = HttpStatus.noContent;
      await response.close();
      return;
    }

    if (path.endsWith('/negotiate')) {
      if (demo.userOfToken(_bearer(request)) == null) {
        await _json(response, 401, _error('Chưa đăng nhập.'));
        return;
      }
      final id = '${DateTime.now().microsecondsSinceEpoch}';
      await _json(response, 200, {
        'connectionId': id,
        'connectionToken': id,
        'negotiateVersion': 1,
        'availableTransports': [
          {
            'transport': 'WebSockets',
            'transferFormats': ['Text'],
          },
        ],
      });
      return;
    }

    try {
      final text = await utf8.decodeStream(request);
      final body = text.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(text) as Map<String, dynamic>;
      String field(String name) => body[name] as String;

      Map<String, dynamic> result = {};
      switch (path) {
        case '/api/auth/register':
          demo.register(
            RegisterData(
              fullName: field('fullName'),
              email: field('email'),
              username: field('username'),
              password: field('password'),
              confirmPassword: field('confirmPassword'),
              acceptedTerms: body['acceptedTerms'] == true,
              phone: body['phone'] as String? ?? '',
              birthDate: DateTime.tryParse(body['birthDate'] as String? ?? ''),
              gender: body['gender'] as String?,
              avatar: body['avatar'] as String?,
            ),
          );
        case '/api/auth/activate':
          demo.verifyOtp(field('email'), field('code'));
        case '/api/auth/resend-otp':
          demo.sendOtp(field('email'));
        case '/api/auth/forgot-password':
          demo.sendOtp(field('email'), reset: true);
        case '/api/auth/reset-password':
          demo.resetPassword(
            field('email'),
            field('otp'),
            field('newPassword'),
          );
        case '/api/auth/logout':
          break;
        case '/api/auth/login':
          result = demo.login(field('username'), field('password')).toJson();
        case '/api/auth/refresh':
          result = demo.refresh(field('refreshToken')).toJson();
        case '/api/users/me' when request.method == 'PUT':
          result = demo
              .updateProfile(
                _bearer(request),
                ProfileUpdate(
                  phone: field('phone'),
                  birthDate: DateTime.tryParse(
                    body['birthDate'] as String? ?? '',
                  ),
                  gender: body['gender'] as String?,
                  avatar: body['avatar'] as String?,
                ),
              )
              .toJson();
        default:
          await _json(response, 404, _error('Không có $path'));
          return;
      }
      await _json(response, 200, result);
    } on ApiException catch (e) {
      await _json(
        response,
        e.status,
        _error(e.message, e.code, {
          ...e.details,
          if (e.fields.isNotEmpty) 'fields': e.fields,
        }),
      );
    } catch (_) {
      await _json(response, 400, _error('Dữ liệu gửi lên không hợp lệ.'));
    }
  }

  /// Cùng dạng lỗi với Backend thật.
  static Map<String, dynamic> _error(
    String message, [
    String code = '',
    Map<String, dynamic> details = const {},
  ]) => {
    'error': {'code': code, 'message': message, 'details': details},
  };

  static String _bearer(HttpRequest request) =>
      (request.headers.value('authorization') ?? '').replaceFirst(
        'Bearer ',
        '',
      );

  Future<void> _json(HttpResponse response, int status, Object body) {
    response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(body));
    return response.close();
  }

  void _serveHub(String user, WebSocket socket) {
    _sockets.add(socket);
    var ready = false;
    var buffer = '';

    void write(Map<String, dynamic> message) {
      if (_sockets.contains(socket)) {
        socket.add('${jsonEncode(message)}$_end');
      }
    }

    void send(String event, Map<String, dynamic> data) => write({
      'type': 1,
      'target': event,
      'arguments': [data],
    });

    final ping = Timer.periodic(
      const Duration(seconds: 10),
      (_) => write({'type': 6}),
    );

    socket.listen(
      (data) {
        buffer += data is String ? data : utf8.decode(data as List<int>);
        final parts = buffer.split(_end);
        buffer = parts.removeLast();
        for (final part in parts) {
          final message = jsonDecode(part) as Map<String, dynamic>;
          if (!ready) {
            ready = true;
            socket.add('{}$_end');
            demo.connect(user, send);
            continue;
          }
          if (message['type'] != 1) continue;
          final id = message['invocationId'];
          final reply = <String, dynamic>{'type': 3, 'invocationId': ?id};
          try {
            reply['result'] = demo.invoke(
              user,
              message['target'] as String,
              message['arguments'] as List,
            );
          } on DemoError catch (e) {
            reply['error'] =
                'An unexpected error occurred invoking '
                "'${message['target']}' on the server. "
                'HubException: ${e.message}';
          }
          if (id != null) write(reply);
        }
      },
      onDone: () {
        ping.cancel();
        _sockets.remove(socket);
        demo.disconnect(user, send);
      },
      onError: (_) {},
      cancelOnError: false,
    );
  }
}

Future<void> main(List<String> args) async {
  final server = await MockServer.start(
    port: args.isEmpty ? 5080 : int.parse(args.first),
  );
  stdout.writeln('Máy chủ giả đang chạy tại ${server.url}');
}
