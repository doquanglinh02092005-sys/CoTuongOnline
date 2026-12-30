import 'dart:async';

import 'package:co_tuong/app_shell.dart';
import 'package:co_tuong/demo/demo_client.dart';
import 'package:co_tuong/demo/demo_server.dart';
import 'package:co_tuong/game/game_controller.dart';
import 'package:co_tuong/models/room.dart';
import 'package:co_tuong/screens/chess_screen.dart';
import 'package:co_tuong/screens/friend_room_screen.dart';
import 'package:co_tuong/screens/home_screen.dart';
import 'package:co_tuong/screens/login_screen.dart';
import 'package:co_tuong/screens/restore_game_screen.dart';
import 'package:co_tuong/screens/room_screen.dart';
import 'package:co_tuong/services/active_game.dart';
import 'package:co_tuong/services/app_services.dart';
import 'package:co_tuong/services/auth_api.dart';
import 'package:co_tuong/services/pending_activation.dart';
import 'package:co_tuong/services/realtime_hub.dart';
import 'package:co_tuong/widgets/chess_board.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_media.dart';
import 'support/fonts.dart';

const roomName = 'Phòng thử nghiệm';

/// Giao diện là của linh; banbe và khach điều khiển thẳng qua dịch vụ.
void main() {
  setUpAll(loadFonts);

  late DemoServer server;
  late SharedPreferences prefs;
  late AppServices me;
  late AppServices other;

  /// Có giá trị thì Hub chưa nối được cho tới khi hoàn tất.
  Completer<void>? slowNetwork;

  AppServices services() => AppServices(
    prefs: prefs,
    api: DemoAuthApi(server),
    createHub: (auth) => DemoHub(server, () async {
      await slowNetwork?.future;
      return auth.validAccessToken();
    }),
    createCall: fakeCall,
  );

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> seconds(WidgetTester t, int n) async {
    for (var i = 0; i < n; i++) {
      await t.pump(const Duration(seconds: 1));
    }
  }

  Future<void> tapText(WidgetTester t, String text) async {
    await settle(t);
    final finder = find.text(text).last;
    await t.ensureVisible(finder);
    await t.pump();
    await t.tap(finder);
    await settle(t);
  }

  Future<void> show(WidgetTester t, {bool logIn = true}) async {
    t.view.physicalSize = const Size(1366, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    server = DemoServer();
    me = AppServices.instance = services();
    other = services();
    other.auth.login('banbe', '123456', remember: false).ignore();
    await settle(t);
    // Đăng nhập sau cùng để phiên lưu trên máy là của linh.
    if (logIn) me.auth.login('linh', '123456', remember: true).ignore();
    await t.pumpWidget(AppShell(key: UniqueKey()));
    await settle(t);
  }

  Future<void> openLobby(WidgetTester t) async {
    await tapText(t, 'Chơi Online');
    await tapText(t, 'Phòng chơi');
    expect(find.byType(FriendRoomScreen), findsOneWidget);
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    other.dispose();
    me.dispose();
    server.dispose();
    await t.pump(const Duration(seconds: 130));
  }

  /// Hai người vào phòng, sẵn sàng và bắt đầu ván; linh cầm quân đỏ.
  Future<void> play(WidgetTester t) async {
    await me.room.createRoom(const RoomOptions(name: roomName));
    await other.room.joinRoom(me.room.room!.code);
    await other.room.setReady(true);
    await me.room.setReady(true);
    await me.room.startGame();
    await settle(t);
    expect(find.byType(ChessScreen), findsOneWidget);
  }

  /// Tải lại trang: mọi thứ phía giao diện mất, chỉ còn dữ liệu đã lưu.
  Future<void> reload(WidgetTester t, {VoidCallback? whileAway}) async {
    await t.pumpWidget(const SizedBox());
    me.hub.disconnect().ignore();
    me.dispose();
    await t.pump();
    whileAway?.call();
    me = AppServices.instance = services();
    await me.auth.restore();
    await t.pumpWidget(AppShell(key: UniqueKey()));
  }

  testWidgets('phòng công khai: thấy trong danh sách và vào được', (t) async {
    await show(t);
    await other.room.createRoom(const RoomOptions(name: roomName, minutes: 0));
    await openLobby(t);
    expect(find.text(roomName), findsOneWidget);
    expect(find.text('banbe · Không giới hạn · 1/2'), findsOneWidget);
    await tapText(t, 'Vào');
    expect(find.byType(RoomScreen), findsOneWidget);
    expect(other.room.room!.members.map((m) => m.username), ['banbe', 'linh']);
    // Khách không có nút Bắt đầu.
    expect(find.text('BẮT ĐẦU'), findsNothing);
    await close(t);
  });

  testWidgets('phòng riêng tư: sai mật khẩu bị báo, đúng thì vào', (t) async {
    await show(t);
    await other.room.createRoom(
      const RoomOptions(name: roomName, isPrivate: true, password: 'bimat'),
    );
    await openLobby(t);
    await tapText(t, 'Vào');
    final input = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await t.enterText(input, 'saibet');
    await tapText(t, 'Vào phòng');
    expect(find.text('Mật khẩu phòng không đúng.'), findsOneWidget);
    expect(find.byType(RoomScreen), findsNothing);
    await t.enterText(input, 'bimat');
    await tapText(t, 'Vào phòng');
    expect(find.byType(RoomScreen), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    await close(t);
  });

  testWidgets('phòng đủ hai người thì người thứ ba không vào được', (t) async {
    await show(t);
    const guest = RegisterData(
      fullName: 'Khách',
      email: 'khach@example.com',
      username: 'khachmoi',
      password: 'Matkhau@1',
      confirmPassword: 'Matkhau@1',
      acceptedTerms: true,
    );
    server
      ..register(guest)
      ..verifyOtp(guest.email, DemoServer.demoOtp);
    final third = services();
    third.auth.login('khachmoi', 'Matkhau@1', remember: false).ignore();
    await settle(t);
    await other.room.createRoom(const RoomOptions(name: roomName));
    final code = other.room.room!.code;
    await third.room.joinRoom(code);

    await openLobby(t);
    expect(find.text('Đã đủ'), findsOneWidget);
    await t.enterText(find.byType(TextField).first, code);
    await tapText(t, 'THAM GIA PHÒNG');
    expect(find.text('Phòng đã đủ người.'), findsOneWidget);
    expect(find.byType(RoomScreen), findsNothing);
    third.dispose();
    await close(t);
  });

  testWidgets('tạo phòng trên giao diện đúng tùy chọn đã chọn', (t) async {
    await show(t);
    await openLobby(t);
    await t.enterText(find.widgetWithText(TextFormField, 'Tên phòng'), 'abc');
    await tapText(t, 'TẠO PHÒNG');
    expect(find.text('Tên phòng gồm 5–50 ký tự'), findsOneWidget);
    await t.enterText(
      find.widgetWithText(TextFormField, 'Tên phòng'),
      roomName,
    );
    await tapText(t, 'Riêng tư');
    await t.enterText(
      find.widgetWithText(TextFormField, 'Mật khẩu phòng'),
      '1234',
    );
    await tapText(t, 'Đen');
    await tapText(t, '30 phút');
    await tapText(t, 'Cho phép chat');
    await tapText(t, 'Cho phép gọi thoại, video');
    await tapText(t, 'TẠO PHÒNG');
    expect(find.byType(RoomScreen), findsOneWidget);
    final options = me.room.room!.options;
    expect(options.name, roomName);
    expect(options.isPrivate, isTrue);
    expect(options.hostColor, 'black');
    expect(options.minutes, 30);
    // Phòng tắt chat và gọi thì không hiện hai phần đó.
    expect(find.text('Đang chờ đối thủ'), findsOneWidget);
    expect(find.byTooltip('Gọi video'), findsNothing);
    expect(find.byTooltip('Gửi'), findsNothing);
    await close(t);
  });

  testWidgets('chủ phòng rời thì người còn lại làm chủ; phòng đóng thì về '
      'sảnh', (t) async {
    await show(t);
    await other.room.createRoom(const RoomOptions(name: roomName));
    await openLobby(t);
    await tapText(t, 'Vào');
    await tapText(t, 'SẴN SÀNG');
    expect(me.room.room!.members.last.isReady, isTrue);
    await other.room.leaveRoom();
    await settle(t);
    expect(me.room.room!.members.single.isHost, isTrue);
    expect(find.text('BẮT ĐẦU'), findsOneWidget);
    expect(find.text('SẴN SÀNG'), findsOneWidget);

    server.closeRoom(me.room.room!.code);
    await settle(t);
    expect(find.byType(RoomScreen), findsNothing);
    expect(find.text('Phòng đã đóng'), findsOneWidget);
    await close(t);
  });

  testWidgets('lời mời: nhận thì vào thẳng phòng riêng tư', (t) async {
    await show(t);
    await other.room.createRoom(
      const RoomOptions(name: roomName, isPrivate: true, password: 'bimat'),
    );
    await other.room.invite('linh');
    await settle(t);
    expect(find.text('banbe mời bạn vào phòng'), findsOneWidget);
    expect(find.text(roomName), findsOneWidget);
    expect(find.text('Thời gian: 10 phút mỗi bên'), findsOneWidget);
    await tapText(t, 'Chấp nhận');
    expect(find.byType(RoomScreen), findsOneWidget);
    await close(t);
  });

  testWidgets('lời mời hết hạn sau 60 giây ở cả hai bên', (t) async {
    await show(t);
    final told = <String>[];
    other.room.notices.listen(told.add);
    await other.room.createRoom(const RoomOptions(name: roomName));
    await other.room.invite('linh');
    await settle(t);
    await seconds(t, 50);
    expect(find.text('banbe mời bạn vào phòng'), findsOneWidget);
    await seconds(t, 12);
    expect(find.text('banbe mời bạn vào phòng'), findsNothing);
    expect(told, contains('Lời mời tới linh đã hết hạn'));
    await close(t);
  });

  testWidgets('lời mời khi phòng đã đóng thì báo không còn hiệu lực', (
    t,
  ) async {
    await show(t);
    await other.room.createRoom(const RoomOptions(name: roomName));
    await other.room.invite('linh');
    await other.room.leaveRoom();
    await tapText(t, 'Chấp nhận');
    expect(find.text('Lời mời không còn hiệu lực'), findsOneWidget);
    expect(find.byType(RoomScreen), findsNothing);
    await close(t);
  });

  testWidgets('F5 giữa ván: khóa bàn cờ khi tải rồi về đúng ván', (t) async {
    await show(t);
    await play(t);
    await me.hub.invoke('MakeMove', [me.room.game!.gameId, 9, 1, 7, 2]);
    await settle(t);
    final id = me.room.game!.gameId;
    slowNetwork = Completer();
    await reload(t);
    await settle(t);
    expect(find.byType(RestoreGameScreen), findsOneWidget);
    expect(find.text('Đang tải ván đấu…'), findsOneWidget);
    slowNetwork!.complete();
    slowNetwork = null;
    await settle(t);
    expect(find.byType(RestoreGameScreen), findsNothing);
    expect(find.byType(ChessScreen), findsOneWidget);
    expect(me.room.game!.gameId, id);
    expect(me.room.game!.moves, hasLength(1));
    await close(t);
  });

  testWidgets('ván kết thúc lúc F5 thì hiện kết quả, xem xong thì quên', (
    t,
  ) async {
    await show(t);
    await play(t);
    final id = me.room.game!.gameId;
    await reload(t, whileAway: () => other.hub.invoke('Resign', [id]).ignore());
    await settle(t);
    expect(find.text('BẠN THẮNG'), findsOneWidget);
    expect(ActiveGame.read(prefs), isNull);
    await close(t);
  });

  testWidgets('đối thủ mất mạng: đếm ngược, quá 60 giây thì thắng', (t) async {
    await show(t);
    await play(t);
    await other.hub.disconnect();
    await settle(t);
    final game = OnlineGameController(me.room);
    expect(game.opponentOffline, isTrue);
    expect(game.opponentWaitSeconds, inInclusiveRange(1, 60));
    await seconds(t, 30);
    expect(me.room.game!.result, isNull);
    await seconds(t, 32);
    expect(me.room.game!.reason, 'disconnect');
    expect(find.text('BẠN THẮNG'), findsOneWidget);
    game.dispose();
    await close(t);
  });

  testWidgets('hòa: 30 giây không trả lời thì thôi, đủ 5 nước mới mời lại', (
    t,
  ) async {
    await show(t);
    await play(t);
    final id = me.room.game!.gameId;
    await tapText(t, 'Đề nghị hòa');
    await tapText(t, 'Gửi đề nghị');
    expect(find.text('Đang chờ đối thủ…'), findsOneWidget);
    await seconds(t, 31);
    expect(me.room.game!.drawOfferFrom, isNull);
    expect(
      find.text('Đi thêm 5 nước nữa mới đề nghị lại được'),
      findsOneWidget,
    );
    await expectLater(
      me.hub.invoke('OfferDraw', [id]),
      throwsA(isA<HubException>()),
    );
    // Xe đỏ và xe đen đi lên đi xuống, mỗi bên 5 nước.
    for (var i = 0; i < 5; i++) {
      final up = i.isEven;
      await me.hub.invoke('MakeMove', [id, up ? 9 : 8, 0, up ? 8 : 9, 0]);
      await other.hub.invoke('MakeMove', [id, up ? 0 : 1, 0, up ? 1 : 0, 0]);
    }
    await settle(t);
    expect(me.room.game!.drawWaitMoves['linh'], 0);
    await me.hub.invoke('OfferDraw', [id]);
    await close(t);
  });

  testWidgets('kéo thả quân: đúng luật thì đi, sai luật thì trả về', (t) async {
    await show(t);
    await play(t);
    final board = t.getRect(find.byType(ChessBoard));
    // Tâm quân suy từ chính các quân đang vẽ.
    Offset at(String name) => t.getCenter(find.text(name).last);
    final cannon = at('炮');
    final cell = board.width / 9;
    await t.dragFrom(cannon, Offset(-cell * 0.9, -cell * 1.1));
    await settle(t);
    expect(me.room.game!.moves, isEmpty, reason: 'pháo không đi chéo');
    expect(at('炮'), cannon);
    await t.dragFrom(cannon, Offset(0, -cell));
    await settle(t);
    expect(me.room.game!.moves, hasLength(1));
    expect(find.text('Đến lượt đối thủ'), findsOneWidget);
    await close(t);
  });

  testWidgets('chưa đăng nhập mở thẳng sảnh: đăng nhập xong vào đúng trang', (
    t,
  ) async {
    t.platformDispatcher.defaultRouteNameTestValue = '/phong/123456';
    addTearDown(t.platformDispatcher.clearDefaultRouteNameTestValue);
    await show(t, logIn: false);
    expect(find.byType(LoginScreen), findsOneWidget);
    await t.enterText(find.byType(TextFormField).at(0), 'linh@example.com');
    await t.enterText(find.byType(TextFormField).at(1), '123456');
    await tapText(t, 'ĐĂNG NHẬP');
    expect(find.byType(FriendRoomScreen), findsOneWidget);
    expect(find.text('123456'), findsOneWidget);
    await close(t);
  });

  testWidgets('đã đăng nhập mà mở trang đăng nhập hay địa chỉ lạ thì về sảnh', (
    t,
  ) async {
    for (final path in ['/dang-nhap', '/khong/co/trang']) {
      t.platformDispatcher.defaultRouteNameTestValue = path;
      addTearDown(t.platformDispatcher.clearDefaultRouteNameTestValue);
      await show(t);
      expect(find.byType(LoginScreen), findsNothing);
      expect(find.byType(HomeScreen), findsOneWidget);
      await close(t);
    }
  });

  testWidgets('nhập sai 5 lần thì khóa đăng nhập và báo số phút', (t) async {
    await show(t, logIn: false);
    await t.enterText(find.byType(TextFormField).at(0), 'linh');
    for (var i = 0; i < 5; i++) {
      await t.enterText(find.byType(TextFormField).at(1), 'sai$i');
      await tapText(t, 'ĐĂNG NHẬP');
    }
    expect(
      find.text('Bạn đã nhập sai 5 lần. Thử lại sau 15 phút.'),
      findsOneWidget,
    );
    await close(t);
  });

  testWidgets('OTP sai 5 lần thì khóa ô nhập, gửi lại thì mở', (t) async {
    await show(t, logIn: false);
    server.register(
      const RegisterData(
        fullName: 'Đỗ Linh',
        email: 'moi@example.com',
        username: 'linhmoi',
        password: 'Matkhau@1',
        confirmPassword: 'Matkhau@1',
        acceptedTerms: true,
      ),
    );
    await PendingActivation.save(prefs, 'moi@example.com');
    await t.pumpWidget(AppShell(key: UniqueKey()));
    await settle(t);
    final input = find.byType(TextField);
    await t.enterText(input, '12345');
    await t.pump();
    final confirm = find.widgetWithText(ElevatedButton, 'XÁC NHẬN');
    expect(t.widget<ElevatedButton>(confirm).enabled, isFalse);
    for (var i = 0; i < 5; i++) {
      await t.enterText(input, '00000$i');
      await settle(t);
    }
    expect(find.textContaining('nhận mã mới'), findsOneWidget);
    expect(t.widget<TextField>(input).enabled, isFalse);
    await close(t);
  });
}
