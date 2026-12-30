import 'dart:convert';

import 'package:co_tuong/app_shell.dart';
import 'package:co_tuong/demo/demo_client.dart';
import 'package:co_tuong/demo/demo_server.dart';
import 'package:co_tuong/screens/home_screen.dart';
import 'package:co_tuong/screens/login_screen.dart';
import 'package:co_tuong/screens/otp_screen.dart';
import 'package:co_tuong/services/app_services.dart';
import 'package:co_tuong/services/auth_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_media.dart';
import 'support/fonts.dart';

const newcomer = RegisterData(
  fullName: 'Đỗ Linh',
  email: 'moi@example.com',
  username: 'linhmoi',
  password: 'Matkhau@1',
  confirmPassword: 'Matkhau@1',
  acceptedTerms: true,
);

Matcher rejected(String code) =>
    throwsA(isA<ApiException>().having((e) => e.code, 'code', code));

void main() {
  group('HttpAuthApi với phản hồi của Backend', () {
    late List<http.Request> sent;

    HttpAuthApi api(Map<String, dynamic> answer) {
      sent = [];
      return HttpAuthApi(
        'http://server',
        MockClient((request) async {
          sent.add(request);
          return http.Response.bytes(utf8.encode(jsonEncode(answer)), 200);
        }),
      );
    }

    Map<String, dynamic> session(String avatarUrl) => {
      'accessToken': 'a',
      'refreshToken': 'r',
      'expiresIn': 900,
      'user': {
        'id': '1',
        'username': 'linhmoi',
        'email': 'moi@example.com',
        'fullName': 'Đỗ Linh',
        'phone': null,
        'birthDate': '2005-10-04',
        'gender': null,
        'avatarUrl': avatarUrl,
      },
    };

    test('đọc hạn dùng, hồ sơ và địa chỉ ảnh khi đăng nhập, làm mới', () async {
      final client = api(session('/avatars/x.png'));
      for (final tokens in [
        await client.login('linhmoi', 'Matkhau@1'),
        await client.refresh('r'),
      ]) {
        final left = tokens.expiresAt.difference(DateTime.now()).inSeconds;
        expect(left, inInclusiveRange(890, 900));
        expect(tokens.user.fullName, 'Đỗ Linh');
        expect(tokens.user.birthDate, DateTime(2005, 10, 4));
        expect(tokens.user.avatar, 'http://server/avatars/x.png');
      }
      final other = api(session('/avatars/default.svg'));
      expect((await other.login('linhmoi', 'Matkhau@1')).user.avatar, isNull);
    });

    test('ảnh cũ thì không gửi lại, bỏ ảnh thì gửi null', () async {
      final client = api(
        session('/avatars/x.png')['user'] as Map<String, dynamic>,
      );
      Future<Map<String, dynamic>> send(String? avatar) async {
        await client.updateProfile(
          'a',
          ProfileUpdate(phone: '', avatar: avatar),
        );
        return jsonDecode(sent.last.body) as Map<String, dynamic>;
      }

      expect(
        await send('http://server/avatars/x.png'),
        isNot(contains('avatar')),
      );
      expect(await send(null), containsPair('avatar', null));
      expect(await send('iVBOR'), containsPair('avatar', 'iVBOR'));
    });

    test('quên mật khẩu gọi đúng đường dẫn và trường', () async {
      final client = api({'success': true});
      await client.forgotPassword('moi@example.com');
      await client.resetPassword('moi@example.com', '123456', 'Matkhau@2');
      expect(sent[0].url.path, '/api/auth/forgot-password');
      expect(sent[1].url.path, '/api/auth/reset-password');
      expect(jsonDecode(sent[1].body), {
        'email': 'moi@example.com',
        'otp': '123456',
        'newPassword': 'Matkhau@2',
      });
    });
  });

  test('OTP bản demo: 5 lần sai, 5 phút, gửi lại sau 60 giây', () {
    var now = DateTime(2026);
    final server = DemoServer(clock: () => now)..register(newcomer);
    void verify(String code) => server.verifyOtp(newcomer.email, code);

    for (var i = 0; i < 4; i++) {
      expect(() => verify('000000'), rejected('OTP_INVALID'));
    }
    expect(() => verify('000000'), rejected('OTP_MAX_ATTEMPTS_EXCEEDED'));
    expect(
      () => verify(DemoServer.demoOtp),
      rejected('OTP_MAX_ATTEMPTS_EXCEEDED'),
    );
    expect(
      () => server.sendOtp(newcomer.email),
      rejected('OTP_RESEND_TOO_SOON'),
    );

    now = now.add(const Duration(seconds: 60));
    server.sendOtp(newcomer.email);
    now = now.add(const Duration(minutes: 5));
    expect(() => verify(DemoServer.demoOtp), rejected('OTP_EXPIRED'));

    server.sendOtp(newcomer.email);
    verify(DemoServer.demoOtp);
    expect(server.login('linhmoi', 'Matkhau@1').user.fullName, 'Đỗ Linh');
    server.dispose();
  });

  group('màn hình', () {
    setUpAll(loadFonts);

    late DemoServer server;

    setUp(() => server = DemoServer());

    Future<void> settle(WidgetTester t) async {
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 150));
      }
    }

    Future<void> open(
      WidgetTester t, [
      Size size = const Size(1366, 1000),
    ]) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      SharedPreferences.setMockInitialValues({});
      AppServices.instance = AppServices(
        prefs: await SharedPreferences.getInstance(),
        api: DemoAuthApi(server),
        createHub: (auth) => DemoHub(server, auth.validAccessToken),
        createCall: fakeCall,
      );
      await t.pumpWidget(AppShell(key: UniqueKey()));
      await settle(t);
    }

    Future<void> tapText(WidgetTester t, String text) async {
      await settle(t);
      final finder = find.text(text).last;
      await t.ensureVisible(finder);
      await t.pump();
      await t.tap(finder);
      await settle(t);
    }

    Future<void> fill(WidgetTester t, List<String> values) async {
      for (final (i, value) in values.indexed) {
        await t.enterText(find.byType(TextFormField).at(i), value);
      }
    }

    Future<void> close(WidgetTester t) async {
      await t.pumpWidget(const SizedBox());
      AppServices.instance.dispose();
      server.dispose();
      await t.pump(const Duration(seconds: 70));
    }

    testWidgets('đăng ký kèm thông tin không bắt buộc, vào hồ sơ thấy đủ', (
      t,
    ) async {
      await open(t);
      await tapText(t, 'Tạo tài khoản mới');
      await fill(t, [
        newcomer.fullName,
        newcomer.email,
        newcomer.username,
        newcomer.password,
        newcomer.confirmPassword,
      ]);
      // Phần không bắt buộc mặc định thu gọn.
      expect(find.text('Số điện thoại'), findsNothing);
      await tapText(t, 'Thông tin thêm (không bắt buộc)');
      await t.enterText(find.byType(TextFormField).at(5), '123');
      await t.enterText(find.byType(TextFormField).at(6), '31022005');
      await tapText(t, 'Nữ');
      await t.ensureVisible(find.byType(Checkbox));
      await t.tap(find.byType(Checkbox));
      await tapText(t, 'ĐĂNG KÝ');
      expect(find.textContaining('Số điện thoại gồm'), findsOneWidget);
      expect(find.textContaining('Ngày sinh không hợp lệ'), findsOneWidget);

      await t.enterText(find.byType(TextFormField).at(5), '+84 912 345 678');
      await t.enterText(find.byType(TextFormField).at(6), '04102005');
      await tapText(t, 'ĐĂNG KÝ');
      await t.enterText(find.byType(TextField), DemoServer.demoOtp);
      await settle(t);
      expect(find.byType(LoginScreen), findsOneWidget);

      final user = server.login('linhmoi', 'Matkhau@1').user;
      expect(user.phone, '0912345678');
      expect(user.birthDate, DateTime(2005, 10, 4));
      expect(user.gender, 'female');
      await close(t);
    });

    testWidgets('chưa kích hoạt: đăng nhập mở màn OTP rồi vào được', (t) async {
      server.register(newcomer);
      await open(t);
      await fill(t, ['linhmoi', 'Matkhau@1']);
      await tapText(t, 'ĐĂNG NHẬP');
      expect(
        find.text('Tài khoản chưa được xác thực. Nhập mã OTP để kích hoạt.'),
        findsOneWidget,
      );
      await tapText(t, 'Nhập mã OTP');
      expect(find.byType(OtpScreen), findsOneWidget);

      await t.enterText(find.byType(TextField), DemoServer.demoOtp);
      await settle(t);
      expect(find.byType(LoginScreen), findsOneWidget);
      await tapText(t, 'ĐĂNG NHẬP');
      expect(find.byType(HomeScreen), findsOneWidget);
      await close(t);
    });

    testWidgets('quên mật khẩu: đổi xong đăng nhập bằng mật khẩu mới', (
      t,
    ) async {
      await open(t);
      await tapText(t, 'Quên mật khẩu?');
      await fill(t, ['khongco@example.com']);
      await tapText(t, 'GỬI MÃ OTP');
      expect(find.text('Email chưa đăng ký.'), findsOneWidget);

      await fill(t, ['linh@example.com']);
      await tapText(t, 'GỬI MÃ OTP');
      expect(find.text('Đặt lại mật khẩu'), findsOneWidget);
      expect(find.textContaining('Gửi lại mã sau'), findsOneWidget);

      await fill(t, ['000000', 'yeu', 'khac']);
      await tapText(t, 'ĐỔI MẬT KHẨU');
      expect(find.textContaining('Mật khẩu cần 8–64'), findsOneWidget);
      expect(find.text('Mật khẩu xác nhận không khớp.'), findsOneWidget);

      await fill(t, ['000000', 'Matkhau@2', 'Matkhau@2']);
      await tapText(t, 'ĐỔI MẬT KHẨU');
      expect(find.textContaining('Bạn còn 4 lần thử'), findsOneWidget);

      await fill(t, [DemoServer.demoOtp]);
      await tapText(t, 'ĐỔI MẬT KHẨU');
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.textContaining('Đã đổi mật khẩu'), findsOneWidget);

      await fill(t, ['linh', '123456']);
      await tapText(t, 'ĐĂNG NHẬP');
      expect(find.byType(HomeScreen), findsNothing);
      await fill(t, ['linh', 'Matkhau@2']);
      await tapText(t, 'ĐĂNG NHẬP');
      expect(find.byType(HomeScreen), findsOneWidget);
      await close(t);
    });

    testWidgets('đăng ký, quên mật khẩu không tràn ở màn nhỏ', (t) async {
      await open(t, const Size(320, 568));
      await tapText(t, 'Tạo tài khoản mới');
      await tapText(t, 'Đăng nhập');
      await tapText(t, 'Quên mật khẩu?');
      await fill(t, ['linh@example.com']);
      await tapText(t, 'GỬI MÃ OTP');
      await tapText(t, 'ĐỔI MẬT KHẨU');
      expect(find.text('Vui lòng nhập đủ 6 số'), findsOneWidget);
      await close(t);
    });
  });
}
