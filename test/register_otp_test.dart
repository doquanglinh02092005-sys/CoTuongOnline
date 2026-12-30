import 'dart:convert';

import 'package:co_tuong/app_shell.dart';
import 'package:co_tuong/demo/demo_client.dart';
import 'package:co_tuong/demo/demo_server.dart';
import 'package:co_tuong/screens/login_screen.dart';
import 'package:co_tuong/screens/otp_screen.dart';
import 'package:co_tuong/services/app_services.dart';
import 'package:co_tuong/services/auth_api.dart';
import 'package:co_tuong/services/pending_activation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_media.dart';
import 'support/fonts.dart';

const data = RegisterData(
  fullName: 'Đỗ Linh',
  email: 'moi@example.com',
  username: 'linhmoi',
  password: 'Matkhau@1',
  confirmPassword: 'Matkhau@1',
  acceptedTerms: true,
);

/// Trả lời bằng đúng dạng JSON của Backend.
http.Response reply(int status, Object body) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json'},
);

Matcher apiError(Object? Function(ApiException e) read, Object? expected) =>
    throwsA(isA<ApiException>().having(read, 'giá trị', expected));

/// AuthApi của bản demo, thêm được lỗi máy chủ theo ý muốn.
class ScriptedApi extends DemoAuthApi {
  ApiException? registerError;
  ApiException? resendError;

  ScriptedApi(super.server);

  @override
  Future<void> register(RegisterData data) async {
    final error = registerError;
    if (error != null) throw error;
    await super.register(data);
  }

  @override
  Future<void> resendOtp(String email) async {
    final error = resendError;
    if (error != null) throw error;
    await super.resendOtp(email);
  }
}

void main() {
  group('HttpAuthApi', () {
    test('đăng ký gửi đủ dữ liệu, kích hoạt đúng đường dẫn', () async {
      final sent = <http.Request>[];
      final api = HttpAuthApi(
        'http://server',
        MockClient((request) async {
          sent.add(request);
          return reply(200, {'success': true});
        }),
      );

      await api.register(data);
      await api.verifyOtp('moi@example.com', '123456');

      expect(sent[0].url.path, '/api/auth/register');
      final body = jsonDecode(sent[0].body) as Map<String, dynamic>;
      expect(body['confirmPassword'], 'Matkhau@1');
      expect(body['acceptedTerms'], true);
      expect(sent[1].url.path, '/api/auth/activate');
      expect(jsonDecode(sent[1].body), {
        'email': 'moi@example.com',
        'code': '123456',
      });
    });

    test('đọc được mã lỗi và lỗi theo từng trường', () async {
      final api = HttpAuthApi(
        'http://server',
        MockClient(
          (_) async => reply(400, {
            'error': {
              'code': 'VALIDATION_ERROR',
              'message': 'Thông tin đăng ký chưa hợp lệ.',
              'details': {
                'fields': {'password': 'Mật khẩu yếu.'},
              },
            },
          }),
        ),
      );

      await expectLater(
        api.register(data),
        apiError((e) => [e.status, e.code, e.fields], [
          400,
          'VALIDATION_ERROR',
          {'password': 'Mật khẩu yếu.'},
        ]),
      );
    });

    test('không đưa câu lỗi kỹ thuật của máy chủ ra ngoài', () async {
      final api = HttpAuthApi(
        'http://server',
        MockClient(
          (_) async => reply(500, {
            'error': {
              'code': 'INTERNAL_ERROR',
              'message': 'An unexpected internal error occurred.',
            },
          }),
        ),
      );

      await expectLater(
        api.resendOtp('moi@example.com'),
        apiError((e) => e.message, 'Có lỗi xảy ra, vui lòng thử lại.'),
      );
    });
  });

  test('che bớt email', () {
    expect(maskEmail('linhdo@gmail.com'), 'li***@gmail.com');
    expect(maskEmail('ab@x.vn'), 'a***@x.vn');
    expect(maskEmail('khongphaiemail'), 'khongphaiemail');
  });

  group('màn hình', () {
    setUpAll(loadFonts);

    late DemoServer server;
    late SharedPreferences prefs;
    late ScriptedApi api;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      server = DemoServer();
      api = ScriptedApi(server);
    });

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
    }

    Future<void> open(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1366, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      AppServices.instance = AppServices(
        prefs: prefs,
        api: api,
        createHub: (auth) => DemoHub(server, auth.validAccessToken),
        createCall: fakeCall,
      );
      await tester.pumpWidget(AppShell(key: UniqueKey()));
      await settle(tester);
    }

    Future<void> tapText(WidgetTester tester, String text) async {
      await settle(tester);
      final finder = find.text(text).last;
      await tester.ensureVisible(finder);
      await tester.pump();
      await tester.tap(finder);
      await settle(tester);
    }

    Future<void> submitRegistration(WidgetTester tester) async {
      await tapText(tester, 'Tạo tài khoản mới');
      final values = [
        data.fullName,
        data.email,
        data.username,
        data.password,
        data.confirmPassword,
      ];
      for (var i = 0; i < values.length; i++) {
        await tester.enterText(find.byType(TextFormField).at(i), values[i]);
      }
      await tester.ensureVisible(find.byType(Checkbox));
      await tester.tap(find.byType(Checkbox));
      await tapText(tester, 'ĐĂNG KÝ');
    }

    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      AppServices.instance.dispose();
      server.dispose();
      await tester.pump(const Duration(seconds: 70));
    }

    testWidgets('lỗi máy chủ hiện đúng ô và mất khi sửa', (t) async {
      api.registerError = const ApiException(400, 'Chưa hợp lệ.', {
        'fullName': 'Họ tên tối đa 100 ký tự.',
        'password': 'Mật khẩu quá dễ đoán.',
      }, 'VALIDATION_ERROR');
      await open(t);
      await submitRegistration(t);
      expect(find.text('Họ tên tối đa 100 ký tự.'), findsOneWidget);
      expect(find.text('Mật khẩu quá dễ đoán.'), findsOneWidget);

      await t.enterText(find.byType(TextFormField).at(3), 'Matkhau@22');
      await t.pump();
      expect(find.text('Mật khẩu quá dễ đoán.'), findsNothing);
      await close(t);
    });

    testWidgets('chưa gửi được thư vẫn sang màn OTP để gửi lại', (t) async {
      api.registerError = const ApiException(
        502,
        'Không gửi được email. Vui lòng bấm Gửi lại mã.',
        {},
        'EMAIL_SEND_FAILED',
        {'accountCreated': true},
      );
      await open(t);
      await submitRegistration(t);
      expect(find.text('Nhập mã OTP'), findsOneWidget);
      expect(
        find.text('Không gửi được email. Vui lòng bấm Gửi lại mã.'),
        findsOneWidget,
      );
      expect(find.textContaining('mo***@example.com'), findsOneWidget);
      expect(find.text('Gửi lại mã'), findsOneWidget);
      await close(t);
    });

    testWidgets('F5 ở màn OTP mở lại màn đó, xác thực xong thì quên', (
      t,
    ) async {
      server.register(data);
      await PendingActivation.save(prefs, data.email);
      await open(t);
      expect(find.text('Nhập mã OTP'), findsOneWidget);

      await t.enterText(find.byType(TextField), DemoServer.demoOtp);
      await settle(t);
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(
        find.text('Xác thực thành công! Bạn có thể đăng nhập.'),
        findsOneWidget,
      );
      expect(PendingActivation.read(prefs), isNull);
      await close(t);
    });

    testWidgets('bấm quay lại thì lần sau không mở lại màn OTP', (t) async {
      await PendingActivation.save(prefs, data.email);
      await open(t);
      await t.pageBack();
      await settle(t);
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(PendingActivation.read(prefs), isNull);
      await close(t);
    });

    testWidgets('tài khoản chờ xác thực không còn thì về đăng nhập', (t) async {
      await PendingActivation.save(prefs, 'daxoa@example.com');
      await open(t);
      await t.enterText(find.byType(TextField), DemoServer.demoOtp);
      await settle(t);
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.text('Email chưa đăng ký.'), findsOneWidget);
      await close(t);
    });

    testWidgets('gửi lại quá sớm thì đếm ngược đúng số giây còn lại', (
      t,
    ) async {
      api.resendError = const ApiException(
        429,
        'Vui lòng đợi 42 giây rồi gửi lại.',
        {},
        'OTP_RESEND_TOO_SOON',
        {'retryAfterSeconds': 42},
      );
      await PendingActivation.save(prefs, data.email);
      await open(t);
      await tapText(t, 'Gửi lại mã');
      expect(
        find.textContaining(RegExp(r'Gửi lại mã sau 4[12]s')),
        findsOneWidget,
      );
      await close(t);
    });
  });
}
