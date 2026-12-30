@Timeout(Duration(seconds: 60))
library;

import 'dart:io';

import 'package:co_tuong/models/room.dart';
import 'package:co_tuong/demo/demo_server.dart';
import 'package:co_tuong/game/game_controller.dart';
import 'package:co_tuong/services/app_services.dart';
import 'package:co_tuong/services/auth_api.dart';
import 'package:co_tuong/services/realtime_hub.dart';
import 'package:co_tuong/services/signalr_hub.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../tool/mock_server.dart';
import 'support/fake_media.dart';

/// Hai tài khoản thật sự nói chuyện qua HTTP và SignalR tới máy chủ giả.
void main() {
  late MockServer server;
  late AppServices a;
  late AppServices b;

  Future<AppServices> client(String username) async {
    final services = AppServices(
      prefs: await SharedPreferences.getInstance(),
      api: HttpAuthApi(server.url),
      createHub: (auth) => SignalRHub(
        url: '${server.url}/hubs/game',
        accessToken: auth.validAccessToken,
      ),
      createCall: fakeCall,
    );
    await services.auth.login(username, '123456', remember: false);
    return services;
  }

  Future<void> until(bool Function() ready, String what) async {
    final end = DateTime.now().add(const Duration(seconds: 12));
    while (!ready()) {
      if (DateTime.now().isAfter(end)) fail('Chờ quá lâu: $what');
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  bool online(AppServices s) => s.hub.status.value == HubStatus.connected;

  setUp(() async {
    // flutter_test chặn mạng thật theo mặc định.
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
    server = await MockServer.start(
      port: 0,
      demo: DemoServer(leaveGrace: const Duration(seconds: 5)),
    );
    a = await client('linh');
    b = await client('banbe');
    await until(() => online(a) && online(b), 'hai bên kết nối Hub');
  });

  tearDown(() async {
    a.dispose();
    b.dispose();
    await a.hub.disconnect();
    await b.hub.disconnect();
    await server.close();
  });

  Future<(OnlineGameController, OnlineGameController)> startGame() async {
    await a.room.createRoom(const RoomOptions());
    await b.room.joinRoom(a.room.room!.code);
    await a.room.setReady(true);
    await b.room.setReady(true);
    await until(() => a.room.room!.allReady, 'sẵn sàng');
    await a.room.startGame();
    await until(
      () => a.room.game != null && b.room.game != null,
      'ván bắt đầu',
    );
    return (OnlineGameController(a.room), OnlineGameController(b.room));
  }

  test('tạo phòng, mời, từ chối, chấp nhận, vào và rời phòng', () async {
    final notices = <String>[];
    a.room.notices.listen(notices.add);
    final invites = <dynamic>[];
    b.room.invites.listen(invites.add);

    await a.room.createRoom(const RoomOptions(minutes: 5));
    final code = a.room.room!.code;
    expect(a.room.room!.members.single.isHost, isTrue);

    await expectLater(
      a.room.invite('khongco'),
      throwsA(
        isA<HubException>().having(
          (e) => e.message,
          'message',
          'khongco không tồn tại hoặc đang ngoại tuyến.',
        ),
      ),
    );

    await a.room.invite('banbe');
    await until(() => invites.length == 1, 'lời mời thứ nhất');
    await b.room.answerInvite(invites[0], false);
    await until(
      () => notices.contains('banbe đã từ chối lời mời'),
      'báo từ chối',
    );
    expect(b.room.room, isNull);

    await a.room.invite('banbe');
    await until(() => invites.length == 2, 'lời mời thứ hai');
    await b.room.answerInvite(invites[1], true);
    expect(b.room.room!.code, code);
    await until(() => a.room.room!.isFull, 'chủ phòng thấy thành viên');
    expect(notices, contains('banbe đã vào phòng'));

    await b.room.leaveRoom();
    await until(() => !a.room.room!.isFull, 'chủ phòng thấy rời phòng');
    expect(notices, contains('banbe đã rời phòng'));

    await expectLater(b.room.joinRoom('000000'), throwsA(isA<HubException>()));
  });

  test('chat gửi, nhận và thu hồi tức thì', () async {
    await a.room.createRoom(const RoomOptions());
    await a.room.sendMessage('đợi mình nhé');
    await b.room.joinRoom(a.room.room!.code);
    expect(b.room.messages.single.text, 'đợi mình nhé');

    await b.room.sendMessage('chào 😀');
    await until(() => a.room.messages.length == 2, 'nhận tin nhắn');
    expect(a.room.messages.last.text, 'chào 😀');

    final mine = b.room.messages.last.id;
    await expectLater(a.room.recallMessage(mine), throwsA(isA<HubException>()));
    await b.room.recallMessage(mine);
    await until(() => a.room.messages.last.recalled, 'thu hồi');
    expect(a.room.messages.last.text, isEmpty);
  });

  test('nước đi đồng bộ, khóa khi chưa đến lượt, hòa và đầu hàng', () async {
    final (ga, gb) = await startGame();
    expect(ga.mySide, isTrue);
    expect(gb.canMove, isFalse);

    gb.tapSquare(3, 0);
    expect(gb.selected, isNull);

    ga.tapSquare(9, 1);
    expect(ga.legalTargets, {7 * 9, 7 * 9 + 2});
    ga.tapSquare(7, 2);
    expect(ga.canMove, isFalse);
    await until(() => gb.moves.length == 1, 'đối thủ nhận nước đi');
    expect(gb.pieceAt(7, 2)?.name, '傌');
    expect(gb.canMove, isTrue);

    ga.offerDraw();
    await until(() => gb.drawOfferedByOpponent, 'đề nghị hòa');
    gb.answerDraw(false);
    await until(() => !ga.drawOfferedByMe && !ga.isOver, 'từ chối hòa');

    gb.resign();
    await until(() => ga.isOver && gb.isOver, 'đầu hàng');
    expect(ga.result!.redWon, isTrue);
    expect(ga.result!.reason, 'resign');
    ga.dispose();
    gb.dispose();
  });

  test('đứt mạng thì tự nối lại; F5 tải lại bàn cờ, lượt và đồng hồ', () async {
    final (ga, gb) = await startGame();
    ga.tapSquare(9, 1);
    ga.tapSquare(7, 2);
    await until(() => gb.moves.length == 1, 'nước đầu');

    // Nối lại rất nhanh nên ghi lại trạng thái thay vì hỏi định kỳ.
    var dropped = false;
    a.hub.status.addListener(() => dropped = dropped || !online(a));
    server.dropConnections();
    await until(() => dropped, 'nhận ra mất mạng');
    await until(() => online(a) && online(b), 'nối lại');
    await until(() => !ga.opponentOffline, 'đối thủ online lại');
    expect(ga.moves, hasLength(1));

    // F5: bỏ hết trạng thái phía client, chỉ còn token.
    gb.dispose();
    final old = b;
    b = await client('banbe');
    old.dispose();
    await until(() => b.room.game != null, 'tải lại ván');
    final reloaded = OnlineGameController(b.room);
    expect(reloaded.pieceAt(7, 2)?.name, '傌');
    expect(reloaded.canMove, isTrue);
    expect(reloaded.blackMs, lessThan(10 * 60000));
    expect(reloaded.blackMs, greaterThan(9 * 60000));

    reloaded.tapSquare(0, 1);
    reloaded.tapSquare(2, 2);
    await until(() => ga.moves.length == 2, 'chơi tiếp sau F5');
    ga.dispose();
    reloaded.dispose();
  });
}
