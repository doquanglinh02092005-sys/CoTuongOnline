import 'dart:ui' as ui;
import 'dart:typed_data';
import 'dart:convert';
import 'dart:io';

import 'package:co_tuong/app_shell.dart';
import 'package:co_tuong/demo/demo_client.dart';
import 'package:co_tuong/demo/demo_server.dart';
import 'package:co_tuong/screens/home_screen.dart';
import 'package:co_tuong/screens/profile_screen.dart';
import 'package:co_tuong/services/app_services.dart';
import 'package:co_tuong/services/auth_api.dart';
import 'package:co_tuong/services/auth_session.dart';
import 'package:co_tuong/widgets/birth_date_field.dart';
import 'package:co_tuong/widgets/avatar_picker.dart';
import 'package:co_tuong/widgets/user_avatar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../tool/mock_server.dart';
import 'support/fake_media.dart';

/// Ảnh PNG 1x1.
const pixel =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGA'
    'WjR9awAAAABJRU5ErkJggg==';

void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  test('kiểm tra số điện thoại và ngày sinh', () {
    for (final ok in ['', '0912345678', '+84 912 345 678', '091.234.5678']) {
      expect(validatePhone(ok), isNull, reason: ok);
    }
    for (final bad in ['123', '0112345678', '09123456789']) {
      expect(validatePhone(bad), isNotNull, reason: bad);
    }
    expect(normalizePhone('+84 912-345-678'), '0912345678');

    for (final ok in ['', '29/02/2004', '04/10/2005']) {
      expect(validateBirthDate(ok), isNull, reason: ok);
    }
    for (final bad in ['29/02/2005', '4/10', '01/01/1899', '01/01/2999']) {
      expect(validateBirthDate(bad), isNotNull, reason: bad);
    }
  });

  test('lưu hồ sơ qua REST, giữ sau khi làm mới token và F5', () async {
    // flutter_test chặn mạng thật theo mặc định.
    HttpOverrides.global = null;
    final server = await MockServer.start(
      port: 0,
      demo: DemoServer(accessTokenLife: const Duration(seconds: 20)),
    );
    final auth = AuthSession(HttpAuthApi(server.url), prefs);
    await auth.login('linh', '123456', remember: true);

    // Token sắp hết hạn nên mỗi lần gọi đều đi kèm một lần làm mới.
    final update = ProfileUpdate(
      phone: '0912345678',
      birthDate: DateTime(2005, 10, 4),
      gender: 'female',
      avatar: pixel,
    );
    await Future.wait([auth.updateProfile(update), auth.validAccessToken()]);
    await auth.validAccessToken();
    expect(auth.user?.phone, '0912345678');
    expect(auth.user?.fullName, 'Linh');
    auth.dispose();

    final reloaded = AuthSession(HttpAuthApi(server.url), prefs);
    await reloaded.restore();
    expect(reloaded.user?.birthDate, DateTime(2005, 10, 4));
    expect(reloaded.user?.gender, 'female');
    expect(reloaded.user?.avatar, pixel);
    reloaded.dispose();

    final other = AuthSession(HttpAuthApi(server.url), prefs);
    await other.login('banbe', '123456', remember: false);
    await expectLater(
      other.updateProfile(const ProfileUpdate(phone: '0912345678')),
      throwsA(
        isA<ApiException>().having((e) => e.fields.keys, 'fields', ['phone']),
      ),
    );
    other.dispose();
    await server.close();
  });

  test('bản demo giữ hồ sơ đã sửa khi máy chủ giả khởi động lại', () async {
    final auth = AuthSession(DemoAuthApi(DemoServer(), prefs), prefs);
    await auth.login('linh', '123456', remember: true);
    await auth.updateProfile(const ProfileUpdate(phone: '0912345678'));
    auth.dispose();

    final again = AuthSession(DemoAuthApi(DemoServer(), prefs), prefs);
    await again.login('linh', '123456', remember: true);
    expect(again.user?.phone, '0912345678');
    again.dispose();
  });

  testWidgets('ảnh đại diện: chỉ nhận JPG, PNG, WebP và cắt vuông giữa ảnh', (
    t,
  ) async {
    expect(isAvatarFormat(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0])), isTrue);
    expect(isAvatarFormat(ascii.encode('RIFF0000WEBP')), isTrue);
    expect(isAvatarFormat(ascii.encode('GIF89a')), isFalse);
    expect(isAvatarFormat(Uint8List(0)), isFalse);
    await t.runAsync(() async {
      // Ảnh ngang 300x100: đỏ hai bên, xanh ở 100x100 giữa.
      final recorder = ui.PictureRecorder();
      Canvas(recorder)
        ..drawColor(const Color(0xFFFF0000), BlendMode.src)
        ..drawRect(
          const Rect.fromLTWH(100, 0, 100, 100),
          Paint()..color = const Color(0xFF00FF00),
        );
      final wide = await recorder.endRecording().toImage(300, 100);
      final png = await wide.toByteData(format: ui.ImageByteFormat.png);
      final bytes = await squareAvatar(png!.buffer.asUint8List());
      expect(isAvatarFormat(bytes), isTrue);
      final image = (await (await ui.instantiateImageCodec(
        bytes,
      )).getNextFrame()).image;
      expect((image.width, image.height), (256, 256));
      final pixels = (await image.toByteData())!;
      for (final x in [4, 128, 251]) {
        final at = (128 * 256 + x) * 4;
        expect(pixels.getUint8(at), lessThan(30), reason: 'cột $x');
        expect(pixels.getUint8(at + 1), greaterThan(220), reason: 'cột $x');
      }
    });
  });

  testWidgets('sửa hồ sơ trên giao diện, trang chủ đổi ảnh theo', (t) async {
    t.view.physicalSize = const Size(1366, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final server = DemoServer();
    final app = AppServices.instance = AppServices(
      prefs: prefs,
      api: DemoAuthApi(server, prefs),
      createHub: (auth) => DemoHub(server, auth.validAccessToken),
      createCall: fakeCall,
    );
    Future<void> settle() async {
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 150));
      }
    }

    Future<void> tap(Finder finder) async {
      await t.ensureVisible(finder);
      await t.tap(finder);
      await settle();
    }

    app.auth.login('linh', '123456', remember: false).ignore();
    await settle();
    await t.pumpWidget(const AppShell());
    await settle();

    await tap(find.byTooltip('Hồ sơ cá nhân'));
    expect(find.byType(ProfileScreen), findsOneWidget);
    expect(find.text('Chưa cập nhật'), findsNWidgets(3));

    await tap(find.text('CHỈNH SỬA HỒ SƠ'));
    await t.enterText(find.byType(TextFormField).at(0), '+84 912 345 678');
    await t.enterText(find.byType(TextFormField).at(1), '04102005');
    expect(find.text('04/10/2005'), findsOneWidget);

    // Back khi chưa lưu phải hỏi, "Sửa tiếp" giữ nguyên dữ liệu đã nhập.
    await t.binding.handlePopRoute();
    await settle();
    await tap(find.text('Sửa tiếp'));
    expect(find.text('04/10/2005'), findsOneWidget);

    // Lịch tiếng Việt mở đúng tháng của ngày đang nhập.
    await tap(find.byTooltip('Chọn trên lịch'));
    expect(find.text('Tháng 10, 2005'), findsOneWidget);
    expect(find.text('T2'), findsOneWidget);
    await tap(find.text('15'));
    await tap(find.text('Chọn'));
    expect(find.text('15/10/2005'), findsOneWidget);

    await tap(find.text('Nữ'));
    await tap(find.text('LƯU THAY ĐỔI'));
    expect(find.text('Nữ'), findsOneWidget);
    expect(find.text('Đã lưu hồ sơ.'), findsOneWidget);
    expect(find.text('0912345678'), findsOneWidget);
    expect(find.text('15/10/2005'), findsOneWidget);

    app.auth
        .updateProfile(const ProfileUpdate(phone: '', avatar: pixel))
        .ignore();
    await settle();
    await t.pageBack();
    await settle();
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(t.widget<UserAvatar>(find.byType(UserAvatar)).image, pixel);

    await t.pumpWidget(const SizedBox());
    app.dispose();
    server.dispose();
    await t.pump(const Duration(seconds: 40));
  });
}
