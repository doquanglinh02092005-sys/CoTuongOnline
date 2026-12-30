import 'package:co_tuong/models/room.dart';
import 'package:co_tuong/app_shell.dart';
import 'package:co_tuong/call/call_controller.dart';
import 'package:co_tuong/call/call_media.dart';
import 'package:co_tuong/demo/demo_client.dart';
import 'package:co_tuong/demo/demo_server.dart';
import 'package:co_tuong/game/bot_engine.dart';
import 'package:co_tuong/game/game_controller.dart';
import 'package:co_tuong/screens/chess_screen.dart';
import 'package:co_tuong/services/app_services.dart';
import 'package:co_tuong/widgets/call_overlay.dart';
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
  late AppServices me;
  late AppServices other;

  AppServices services() => AppServices(
    prefs: prefs,
    api: DemoAuthApi(server),
    createHub: (auth) => DemoHub(server, auth.validAccessToken),
    createCall: fakeCall,
  );

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> seconds(WidgetTester t, int n) async {
    for (var i = 0; i < n; i++) {
      await t.pump(const Duration(seconds: 1));
    }
  }

  /// Mở app và vào ván online giữa linh (màn hình) và banbe.
  Future<void> open(WidgetTester t, Size size) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    server = DemoServer();
    FakeMedia.denied = null;
    FakeMedia.opened.clear();
    me = AppServices.instance = services();
    other = services();
    await t.pumpWidget(AppShell(key: UniqueKey()));
    me.auth.login('linh', '123456', remember: false).ignore();
    other.auth.login('banbe', '123456', remember: false).ignore();
    await settle(t);
    await me.room.createRoom(const RoomOptions());
    await other.room.joinRoom(me.room.room!.code);
    await other.room.setReady(true);
    await me.room.setReady(true);
    await me.room.startGame();
    await settle(t);
    expect(find.byType(ChessScreen), findsOneWidget);
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    other.dispose();
    me.dispose();
    server.dispose();
    await t.pump(const Duration(seconds: 40));
  }

  Future<void> connect(WidgetTester t) async {
    await me.call.call(withVideo: true);
    await settle(t);
    await other.call.accept();
    await settle(t);
    expect(me.call.phase, CallPhase.connected);
  }

  Finder mark(String label) =>
      find.byWidgetPredicate((w) => w is Icon && w.semanticLabel == label);

  Rect cardAround(WidgetTester t, Finder inside) => t.getRect(
    find.ancestor(of: inside, matching: find.byType(Material)).last,
  );

  void expectClear(WidgetTester t, Rect rect) {
    expect(
      rect.overlaps(t.getRect(find.byType(ChessBoard))),
      isFalse,
      reason: 'che bàn cờ: $rect',
    );
    for (final clock
        in find.textContaining(RegExp(r'^\d\d:\d\d$')).evaluate()) {
      final box = clock.renderObject! as RenderBox;
      final area = box.localToGlobal(Offset.zero) & box.size;
      expect(rect.overlaps(area), isFalse, reason: 'che đồng hồ $area: $rect');
    }
  }

  for (final size in const [
    Size(320, 568),
    Size(390, 844),
    Size(800, 360),
    Size(1024, 768),
    Size(1280, 650),
    Size(1600, 900),
  ]) {
    testWidgets('popup gọi đến không che bàn cờ, đồng hồ ở $size', (t) async {
      await open(t, size);
      await other.call.call(withVideo: true);
      await settle(t);
      final title = find.text('banbe đang gọi video');
      expect(title, findsOneWidget);
      expect(find.textContaining('Tự hủy sau 00:'), findsOneWidget);
      expectClear(t, cardAround(t, title));

      // Không ai trả lời: hai bên được báo và popup đóng.
      final told = <String>[];
      other.call.notices.listen((n) => told.add(n.text));
      await seconds(t, 31);
      expect(title, findsNothing);
      final notice = find.text('Bạn không trả lời cuộc gọi của banbe');
      expect(notice, findsOneWidget);
      expectClear(t, cardAround(t, notice));
      expect(told, ['linh không trả lời']);
      await seconds(t, 7);
      expect(notice, findsNothing);
      await close(t);
    });
  }

  testWidgets('màn 1280: khung lớn nằm cột phải, thu gọn, mở lại, kéo', (
    t,
  ) async {
    await open(t, const Size(1280, 720));
    await me.call.call(withVideo: true);
    await settle(t);
    expect(find.text('Đang đổ chuông…'), findsOneWidget);
    await other.call.accept();
    await settle(t);
    expect(find.text('Bạn'), findsOneWidget);

    final hangUp = find.text('Kết thúc');
    Rect panel() => cardAround(t, find.byIcon(Icons.drag_indicator));
    final start = panel();
    expectClear(t, start);
    // Không đè lên bảng chức năng bên phải bàn cờ.
    expect(
      start.overlaps(
        t.getRect(find.widgetWithText(OutlinedButton, 'Đề nghị hòa')),
      ),
      isFalse,
    );
    expect(start.left, greaterThan(t.getRect(find.byType(ChessBoard)).right));

    await t.drag(find.byIcon(Icons.drag_indicator), const Offset(-30, 150));
    await settle(t);
    expect(panel().topLeft, isNot(start.topLeft));

    // Thả lên bàn cờ thì khung tự lùi ra.
    await t.drag(find.byIcon(Icons.drag_indicator), const Offset(-800, 0));
    await settle(t);
    expectClear(t, panel());

    await t.tap(find.text('thu gọn'));
    await settle(t);
    expect(hangUp, findsNothing);
    await t.tap(find.bySemanticsLabel('Mở lại khung cuộc gọi'));
    await settle(t);
    expect(hangUp, findsOneWidget);
    await t.tap(hangUp);
    await settle(t);
    expect(other.call.phase, CallPhase.idle);
    expect(me.room.game!.result, isNull);
    await close(t);
  });

  testWidgets('trạng thái đối thủ, mạng yếu, nút tắt và đổi thoại/video', (
    t,
  ) async {
    await open(t, const Size(1280, 720));
    await connect(t);
    expect(mark('banbe đang tắt micro'), findsNothing);
    other.call.toggleMic();
    await other.call.toggleCamera();
    await settle(t);
    expect(mark('banbe đang tắt micro'), findsOneWidget);
    expect(mark('banbe đang tắt camera'), findsOneWidget);

    final media = FakeMedia.opened.first;
    media.weak = true;
    await seconds(t, 4);
    expect(mark('Mạng yếu'), findsOneWidget);
    expect(media.lowQuality, isTrue);
    media.weak = false;
    await seconds(t, 12);
    expect(mark('Mạng yếu'), findsNothing);
    expect(media.lowQuality, isFalse);

    await t.tap(find.text('Camera'));
    await settle(t);
    expect(find.text('Camera đang tắt'), findsOneWidget);
    expect(other.call.peerCamOn, isFalse);
    await t.tap(find.text('Chuyển sang gọi thoại'));
    await settle(t);
    expect(other.call.video, isFalse);
    expect(find.text('Chuyển sang gọi video'), findsOneWidget);
    await close(t);
  });

  testWidgets('mất kết nối: đếm giây, quá 15 giây thì báo, ván vẫn chạy', (
    t,
  ) async {
    await open(t, const Size(1280, 720));
    await connect(t);
    // Bên kia mất hẳn mạng nên không trả lời lời mời nối lại.
    final told = <String>[];
    other.call.notices.listen((n) => told.add(n.text));
    FakeMedia.frozen = true;
    addTearDown(() => FakeMedia.frozen = false);
    FakeMedia.opened.first.onLink!(MediaLink.interrupted);
    await seconds(t, 9);
    expect(find.text('Đang kết nối lại… 00:09'), findsOneWidget);
    await seconds(t, 7);
    expect(me.call.phase, CallPhase.idle);
    expect(find.text(CallController.lostMessage), findsOneWidget);
    expect(told, [CallController.lostMessage]);
    expect(me.room.game!.result, isNull);
    await close(t);
  });

  testWidgets('không có camera: hiện nút Gọi thoại và gọi được', (t) async {
    await open(t, const Size(390, 844));
    FakeMedia.denied = const MediaException(
      MediaErrorKind.denied,
      camera: true,
    );
    await t.tap(find.byTooltip('Gọi video'));
    await settle(t);
    expect(find.textContaining('Camera đang bị chặn'), findsOneWidget);
    await t.tap(find.text('Gọi thoại'));
    await settle(t);
    expect(me.call.phase, CallPhase.ringing);
    expect(other.call.video, isFalse);
    await close(t);
  });

  for (final (level, texts) in [
    (BotLevel.easy, ['Đi lại · không giới hạn', 'Gợi ý · không giới hạn']),
    (BotLevel.medium, ['Đi lại · còn 3/3', 'Gợi ý · còn 3/3']),
    (BotLevel.hard, ['Đi lại', 'Gợi ý', 'Mức Khó không có đi lại và gợi ý']),
  ]) {
    testWidgets('nút đi lại, gợi ý ở mức ${level.label}', (t) async {
      t.view.physicalSize = const Size(1280, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      server = DemoServer();
      me = AppServices.instance = services();
      await t.pumpWidget(
        MaterialApp(
          home: ChessScreen(
            username: 'linh',
            controller: LocalGameController(minutes: 5, botLevel: level),
          ),
        ),
      );
      for (final text in texts) {
        expect(find.text(text), findsOneWidget);
      }
      final hint = find.widgetWithText(OutlinedButton, texts[1]);
      expect(t.widget<OutlinedButton>(hint).enabled, level != BotLevel.hard);
      if (level != BotLevel.hard) {
        await t.runAsync(() async {
          await t.tap(hint);
          await Future<void>.delayed(const Duration(seconds: 3));
        });
        await t.pump();
        expect(find.byType(HintMark), findsNWidgets(2));
        if (level == BotLevel.medium) {
          expect(find.text('Gợi ý · còn 2/3'), findsOneWidget);
        }
      }
      await t.pumpWidget(const SizedBox());
      me.dispose();
      server.dispose();
      await t.pump(const Duration(seconds: 5));
    });
  }

  test('cột cuộc gọi đủ chỗ cho khung lớn', () {
    expect(CallOverlay.columnWidth, greaterThan(288));
  });
}
