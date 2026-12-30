import 'package:co_tuong/models/room.dart';
import 'package:co_tuong/app_shell.dart';
import 'package:co_tuong/demo/demo_client.dart';
import 'package:co_tuong/demo/demo_server.dart';
import 'package:co_tuong/game/game_controller.dart';
import 'package:co_tuong/screens/bot_setup_screen.dart';
import 'package:co_tuong/screens/chess_screen.dart';
import 'package:co_tuong/screens/home_screen.dart';
import 'package:co_tuong/screens/login_screen.dart';
import 'package:co_tuong/screens/room_screen.dart';
import 'package:co_tuong/services/app_services.dart';
import 'package:co_tuong/services/auth_api.dart';
import 'package:co_tuong/services/pending_activation.dart';
import 'package:co_tuong/widgets/chess_board.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_media.dart';
import 'support/fonts.dart';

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
      find.text('Tên đăng nhập hoặc mật khẩu không đúng.'),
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
    // Tài khoản đã có sẵn để máy chủ báo trùng tên.
    server.register(
      const RegisterData(
        fullName: 'Kỳ Thủ Cũ',
        email: 'cu@example.com',
        username: 'kythu_cu',
        password: 'Matkhau@1',
        confirmPassword: 'Matkhau@1',
        acceptedTerms: true,
      ),
    );
    server.verifyOtp('cu@example.com', DemoServer.demoOtp);
    await open(t, const Size(1366, 1000));
    await tapText(t, 'Tạo tài khoản mới');
    bool canSubmit() => t
        .widget<ElevatedButton>(find.widgetWithText(ElevatedButton, 'ĐĂNG KÝ'))
        .enabled;
    expect(canSubmit(), isFalse);
    // Rời ô nào thì ô đó mới báo lỗi.
    final messages = [
      'Vui lòng nhập họ tên.',
      'Email không đúng định dạng.',
      'Tên đăng nhập gồm 6–30 ký tự, chỉ dùng chữ, số và dấu gạch dưới.',
      'Mật khẩu cần 8–64 ký tự, gồm chữ hoa, chữ thường, số và ký tự đặc biệt.',
      'Mật khẩu xác nhận không khớp.',
    ];
    for (final (i, wrong) in ['', 'sai', 'a b', 'yeu', 'khac'].indexed) {
      await t.showKeyboard(find.byType(TextFormField).at(i));
      await t.enterText(find.byType(TextFormField).at(i), wrong);
      await t.pump();
      expect(find.text(messages[i]), findsNothing);
      FocusManager.instance.primaryFocus?.unfocus();
      await t.pump();
      await t.pump();
      expect(find.text(messages[i]), findsOneWidget);
    }

    final values = [
      'Đỗ Linh',
      'moi@example.com',
      'kythu_cu',
      'Matkhau@1',
      'Matkhau@1',
    ];
    for (var i = 0; i < 5; i++) {
      await t.enterText(find.byType(TextFormField).at(i), values[i]);
    }
    await t.pump();
    expect(canSubmit(), isFalse, reason: 'chưa đồng ý điều khoản');
    await t.ensureVisible(find.byType(Checkbox));
    await t.tap(find.byType(Checkbox));
    await t.pump();
    expect(canSubmit(), isTrue);
    // Sửa mật khẩu thì ô xác nhận được kiểm tra lại.
    await t.enterText(find.byType(TextFormField).at(3), 'Matkhau@2');
    await t.pump();
    expect(find.text('Mật khẩu xác nhận không khớp.'), findsOneWidget);
    expect(canSubmit(), isFalse);
    await t.enterText(find.byType(TextFormField).at(3), 'Matkhau@1');
    await tapText(t, 'ĐĂNG KÝ');
    expect(find.text('Tên tài khoản đã tồn tại'), findsOneWidget);

    await t.enterText(find.byType(TextFormField).at(2), 'linhmoi');
    await t.pump();
    expect(find.text('Tên tài khoản đã tồn tại'), findsNothing);
    await tapText(t, 'ĐĂNG KÝ');
    expect(find.text('Nhập mã OTP'), findsOneWidget);
    expect(find.textContaining('Gửi lại mã sau'), findsOneWidget);

    await t.enterText(find.byType(TextField), '000000');
    await settle(t);
    expect(find.text('Mã OTP không đúng. Bạn còn 4 lần thử.'), findsOneWidget);

    await t.enterText(find.byType(TextField), '123456');
    await settle(t);
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(PendingActivation.read(prefs), isNull);
    await close(t);
  });

  testWidgets('phòng chờ, vào ván và nhận popup hòa trên giao diện', (t) async {
    await open(t, const Size(1366, 768));
    await logIn(t);
    final other = services();
    other.auth.login('banbe', '123456', remember: false).ignore();
    await settle(t);

    await AppServices.instance.room.createRoom(const RoomOptions());
    await settle(t);
    expect(find.byType(RoomScreen), findsOneWidget);
    expect(find.text('Đang chờ đối thủ'), findsOneWidget);

    await other.room.joinRoom(AppServices.instance.room.room!.code);
    await settle(t);
    expect(find.text('Chưa sẵn sàng'), findsNWidgets(2));
    ElevatedButton start() =>
        t.widget(find.widgetWithText(ElevatedButton, 'BẮT ĐẦU'));
    expect(start().enabled, isFalse);
    await other.room.setReady(true);
    await settle(t);
    expect(start().enabled, isFalse, reason: 'mới một người sẵn sàng');
    await tapText(t, 'SẴN SÀNG');
    expect(start().enabled, isTrue);
    await tapText(t, 'BẮT ĐẦU');
    expect(find.byType(ChessScreen), findsOneWidget);

    await other.hub.invoke('OfferDraw', [other.room.game!.gameId]);
    await settle(t);
    expect(find.text('banbe đề nghị hòa'), findsOneWidget);
    await tapText(t, 'Chấp nhận');
    expect(find.text('HÒA CỜ'), findsOneWidget);
    await tapText(t, 'Về phòng chờ');
    expect(find.byType(RoomScreen), findsOneWidget);
    expect(find.byType(ChessScreen), findsNothing);
    other.dispose();
    await close(t);
  });

  testWidgets('chơi với máy: báo sai luật, để dở, tiếp tục, lưu và tải ván', (
    t,
  ) async {
    await open(t, const Size(1366, 1000));
    await logIn(t);
    await tapText(t, 'Chơi với máy');
    expect(find.text('Thống kê với máy'), findsOneWidget);
    await tapText(t, 'BẮT ĐẦU');

    LocalGameController game() =>
        t.widget<ChessScreen>(find.byType(ChessScreen)).controller!;
    game().tapSquare(9, 0);
    game().tapSquare(5, 5);
    await settle(t);
    expect(find.textContaining('Nước đi sai luật: Xe'), findsOneWidget);
    game().tapSquare(9, 0);

    // Pháo đỏ ăn Mã đen.
    game().tapSquare(7, 1);
    game().tapSquare(0, 1);
    await settle(t);
    expect(find.text('Quân đen mất: 1'), findsOneWidget);
    final moves = game().moves.length;

    await tapText(t, 'Lưu ván');
    await tapText(t, 'Thoát trận');
    await tapText(t, 'Để chơi tiếp sau');
    expect(find.byType(HomeScreen), findsOneWidget);

    await tapText(t, 'Chơi với máy');
    await tapText(t, 'TIẾP TỤC VÁN DỞ');
    expect(game().moves.length, greaterThanOrEqualTo(moves));
    await tapText(t, 'Đầu hàng');
    await tapText(t, 'Đầu hàng');
    expect(find.text('BẠN THUA'), findsOneWidget);
    await tapText(t, 'Xem bàn cờ');
    final stats = AppServices.instance.games.botStats;
    expect(stats.values.map((s) => s.losses), [1, 0, 0]);
    await tapText(t, 'Thoát trận');

    await t.tap(find.byTooltip('Ván đã lưu'));
    await settle(t);
    await tapText(t, 'Chơi tiếp');
    expect(game().moves, hasLength(greaterThanOrEqualTo(moves)));
    await tapText(t, 'Thoát trận');
    await tapText(t, 'Bỏ ván');
    await t.tap(find.byTooltip('Ván đã lưu'));
    await settle(t);
    await t.tap(find.byTooltip('Xóa ván'));
    await settle(t);
    await tapText(t, 'Xóa ván');
    expect(find.text('Chưa có ván nào được lưu'), findsOneWidget);
    await close(t);
  });

  testWidgets('chat: badge chưa đọc, emoji, câu nhanh, gửi lỗi', (t) async {
    await open(t, const Size(360, 640));
    await logIn(t);
    final app = AppServices.instance;
    final other = services();
    other.auth.login('banbe', '123456', remember: false).ignore();
    await settle(t);
    await app.room.createRoom(const RoomOptions());
    await other.room.joinRoom(app.room.room!.code);
    await other.room.setReady(true);
    await app.room.setReady(true);
    await app.room.startGame();
    await settle(t);

    await other.room.sendMessage('xin chào');
    await other.room.sendMessage('bạn ơi');
    await settle(t);
    expect(find.text('2'), findsWidgets);
    await t.tap(find.byTooltip('Trò chuyện'));
    await settle(t);
    await t.tap(find.byTooltip('Câu chat nhanh'));
    await settle(t);
    await tapText(t, 'Chào bạn!');
    expect(other.room.messages.last.text, 'Chào bạn!');
    expect(find.textContaining('Đã gửi'), findsOneWidget);
    await t.tap(find.byTooltip('Emoji'));
    await settle(t);
    await tapText(t, '😀');
    await t.tap(find.byTooltip('Gửi'));
    await settle(t);
    expect(other.room.messages.last.text, '😀');
    expect(app.room.outgoing, isEmpty);

    await app.hub.disconnect();
    await app.room.sendMessage('mất mạng');
    await settle(t);
    expect(find.textContaining('Chưa gửi được'), findsOneWidget);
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
      await t.tap(find.byTooltip('Hồ sơ cá nhân'));
      await settle(t);
      await tapText(t, 'CHỈNH SỬA HỒ SƠ');
      await t.enterText(find.byType(TextFormField).first, '123');
      await t.enterText(find.byType(TextFormField).last, '31022005');
      await tapText(t, 'LƯU THAY ĐỔI');
      expect(find.textContaining('Số điện thoại gồm'), findsOneWidget);
      expect(find.textContaining('Ngày sinh không hợp lệ'), findsOneWidget);
      await t.ensureVisible(find.byTooltip('Chọn trên lịch'));
      await t.tap(find.byTooltip('Chọn trên lịch'));
      await settle(t);
      await tapText(t, 'Hủy');
      await tapText(t, 'Hủy');
      await tapText(t, 'Bỏ thay đổi');
      await t.pageBack();
      await settle(t);
      await t.tap(find.byTooltip('Cài đặt').first);
      await settle(t);
      await tapText(t, 'Hoàn tất');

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
      await app.room.createRoom(const RoomOptions());
      await other.room.joinRoom(app.room.room!.code);
      await other.room.setReady(true);
      await app.room.setReady(true);
      await app.room.startGame();
      await settle(t);
      await app.call.call(withVideo: true);
      await other.call.accept();
      await settle(t);
      // Khung lớn ghi chữ, khung nhỏ chỉ có biểu tượng.
      final hangUp = find.byWidgetPredicate(
        (w) =>
            w is Text && w.data == 'Kết thúc' ||
            w is Icon && w.icon == Icons.call_end,
      );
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
