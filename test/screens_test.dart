import 'dart:io';

import 'package:co_tuong/app_shell.dart';
import 'package:co_tuong/demo/demo_client.dart';
import 'package:co_tuong/demo/demo_server.dart';
import 'package:co_tuong/screens/bot_setup_screen.dart';
import 'package:co_tuong/screens/chess_screen.dart';
import 'package:co_tuong/screens/home_screen.dart';
import 'package:co_tuong/screens/login_screen.dart';
import 'package:co_tuong/screens/room_screen.dart';
import 'package:co_tuong/services/app_services.dart';
import 'package:co_tuong/widgets/chess_board.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_media.dart';

/// Phông mặc định của flutter_test rộng hơn thật, làm sai kết quả đo tràn.
Future<void> loadFonts() async {
  final dir =
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
  for (final family in ['Roboto', 'Georgia']) {
    final loader = FontLoader(family);
    for (final weight in ['Regular', 'Medium', 'Bold']) {
      final bytes = File('$dir/Roboto-$weight.ttf').readAsBytes();
      loader.addFont(bytes.then(ByteData.sublistView));
    }
    await loader.load();
  }
}

void main() {
  setUpAll(loadFonts);

  late DemoServer server;
  late SharedPreferences prefs;

  AppServices services() => AppServices(
    prefs: prefs,
    api: DemoAuthApi(server),
    createHub: (auth) => DemoHub(server, auth.validAccessToken),
    createCall: fakeCall,
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    server = DemoServer();
  });

  Future<void> open(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    AppServices.instance = services();
    await AppServices.instance.auth.restore();
    await tester.pumpWidget(AppShell(key: UniqueKey()));
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    // Chờ trang cuộn xong tới ô vừa nhập trước khi tìm nút.
    await settle(tester);
    final finder = find.text(text).last;
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await settle(tester);
  }

  Future<void> logIn(WidgetTester tester) async {
    await tester.enterText(find.byType(TextFormField).at(0), 'linh');
    await tester.enterText(find.byType(TextFormField).at(1), '123456');
    await tapText(tester, 'ĐĂNG NHẬP');
    expect(find.byType(HomeScreen), findsOneWidget);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    AppServices.instance.dispose();
    server.dispose();
    await tester.pump(const Duration(seconds: 40));
  }

  testWidgets('sai mật khẩu hiện lỗi; đăng xuất quay về đăng nhập', (t) async {
    await open(t, const Size(1366, 768));
    await t.enterText(find.byType(TextFormField).at(0), 'linh');
    await t.enterText(find.byType(TextFormField).at(1), 'saimatkhau');
    await tapText(t, 'ĐĂNG NHẬP');
    expect(
      find.text('Tên tài khoản hoặc mật khẩu không đúng.'),
      findsOneWidget,
    );

    await logIn(t);
    await t.tap(find.byTooltip('Đăng xuất'));
    await settle(t);
    await tapText(t, 'Đăng xuất');
    expect(find.byType(LoginScreen), findsOneWidget);
    await close(t);
  });

  testWidgets('đăng ký: lỗi từng trường, lỗi máy chủ, OTP và gửi lại', (
    t,
  ) async {
    await open(t, const Size(1366, 1000));
    await tapText(t, 'Tạo tài khoản mới');
    await tapText(t, 'TẠO TÀI KHOẢN');
    for (final text in [
      'Vui lòng nhập họ và tên',
      'Email không hợp lệ',
      'Tên tài khoản tối thiểu 4 ký tự',
      'Mật khẩu tối thiểu 6 ký tự',
      'Vui lòng xác nhận mật khẩu',
    ]) {
      expect(find.text(text), findsOneWidget);
    }

    final values = ['Đỗ Linh', 'moi@example.com', 'linh', 'matkhau', 'matkhau'];
    for (var i = 0; i < 5; i++) {
      await t.enterText(find.byType(TextFormField).at(i), values[i]);
    }
    await t.ensureVisible(find.byType(Checkbox));
    await t.tap(find.byType(Checkbox));
    await tapText(t, 'TẠO TÀI KHOẢN');
    expect(find.text('Tên tài khoản đã tồn tại'), findsOneWidget);

    await t.enterText(find.byType(TextFormField).at(2), 'linhmoi');
    await t.pump();
    expect(find.text('Tên tài khoản đã tồn tại'), findsNothing);
    await tapText(t, 'TẠO TÀI KHOẢN');
    expect(find.text('Nhập mã OTP'), findsOneWidget);
    expect(find.textContaining('Gửi lại mã sau'), findsOneWidget);

    await t.enterText(find.byType(TextField), '000000');
    await settle(t);
    expect(find.text('Mã OTP không đúng hoặc đã hết hạn.'), findsOneWidget);

    await t.enterText(find.byType(TextField), '123456');
    await settle(t);
    expect(find.byType(LoginScreen), findsOneWidget);
    await close(t);
  });

  testWidgets('phòng chờ, vào ván và nhận popup hòa trên giao diện', (t) async {
    await open(t, const Size(1366, 768));
    await logIn(t);
    final other = services();
    other.auth.login('banbe', '123456', remember: false).ignore();
    await settle(t);

    await AppServices.instance.room.createRoom(10);
    await settle(t);
    expect(find.byType(RoomScreen), findsOneWidget);
    expect(find.text('CHỜ NGƯỜI CHƠI'), findsOneWidget);

    await other.room.joinRoom(AppServices.instance.room.room!.code);
    await settle(t);
    expect(find.text('Chưa sẵn sàng'), findsOneWidget);
    await other.room.setReady(true);
    await settle(t);
    await tapText(t, 'BẮT ĐẦU');
    expect(find.byType(ChessScreen), findsOneWidget);

    await other.hub.invoke('OfferDraw', [other.room.game!.gameId]);
    await settle(t);
    expect(find.text('banbe muốn hòa ván này.'), findsOneWidget);
    await tapText(t, 'Chấp nhận');
    expect(find.text('HÒA CỜ'), findsOneWidget);
    await tapText(t, 'Về phòng chờ');
    expect(find.byType(RoomScreen), findsOneWidget);
    expect(find.byType(ChessScreen), findsNothing);
    other.dispose();
    await close(t);
  });

  testWidgets('nút Back của hệ thống hỏi trước khi thoát trận', (t) async {
    await open(t, const Size(1366, 768));
    await logIn(t);
    await tapText(t, 'Hai người chơi');
    await t.binding.handlePopRoute();
    await settle(t);
    expect(find.text('Bạn có muốn thoát khỏi trận đấu?'), findsOneWidget);
    expect(find.byType(ChessScreen), findsOneWidget);
    await close(t);
  });

  for (final size in const [
    Size(320, 568),
    Size(360, 640),
    Size(800, 360),
    Size(1366, 650),
  ]) {
    testWidgets('không tràn giao diện ở $size', (t) async {
      await open(t, size);
      await logIn(t);
      for (final tip in ['Hồ sơ cá nhân', 'Cài đặt']) {
        await t.tap(find.byTooltip(tip).first);
        await settle(t);
        await tapText(t, tip == 'Cài đặt' ? 'Hoàn tất' : 'Đóng');
      }

      await tapText(t, 'Chơi với máy');
      expect(find.byType(BotSetupScreen), findsOneWidget);
      await tapText(t, 'BẮT ĐẦU');
      final board = t.getSize(find.byType(ChessBoard));
      expect(board.width, greaterThan(230));

      // Khung gọi video không được đè lên bàn cờ.
      final app = AppServices.instance;
      final other = services();
      other.auth.login('banbe', '123456', remember: false).ignore();
      await settle(t);
      await app.room.createRoom(10);
      await other.room.joinRoom(app.room.room!.code);
      await other.room.setReady(true);
      await app.room.startGame();
      await settle(t);
      await app.call.call(withVideo: true);
      await other.call.accept();
      await settle(t);
      final hangUp = find.byIcon(Icons.call_end);
      expect(hangUp, findsOneWidget);
      final panel = t.getRect(
        find.ancestor(of: hangUp, matching: find.byType(Material)).last,
      );
      final pip = t.getRect(
        find.ancestor(of: hangUp, matching: find.byType(GestureDetector)).last,
      );
      expect(panel.isEmpty, isFalse);
      expect(
        pip.overlaps(t.getRect(find.byType(ChessBoard))),
        isFalse,
        reason: 'khung video $pip',
      );
      other.dispose();
      await close(t);
    });
  }
}
