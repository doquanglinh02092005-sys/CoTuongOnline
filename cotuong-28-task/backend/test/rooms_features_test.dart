import 'package:co_tuong_backend/models/match_history_model.dart';
import 'package:co_tuong_backend/models/room_member_model.dart';
import 'package:co_tuong_backend/models/room_model.dart';
import 'package:co_tuong_backend/services/room_service.dart';
import 'package:test/test.dart';

import 'feature_stack.dart';

void main() {
  late FeatureStack stack;

  setUp(() {
    stack = FeatureStack();
    for (final id in ['an', 'binh', 'chi']) {
      stack.addUser(id);
    }
  });
  tearDown(() => stack.dispose());

  Future<ApiResult> create(
    String userId, [
    Map<String, dynamic> changes = const {},
  ]) =>
      stack.request(
        'POST',
        '/api/rooms',
        userId: userId,
        body: {'name': 'Ván tối nay', 'type': 'public', ...changes},
      );

  Future<ApiResult> join(String userId, String code, [String? password]) =>
      stack.request(
        'POST',
        '/api/rooms/join',
        userId: userId,
        body: {'code': code, if (password != null) 'password': password},
      );

  Map<String, dynamic> roomOf(ApiResult result) =>
      result.body['room'] as Map<String, dynamic>;

  group('MC 34 - tạo phòng', () {
    test('người tạo là chủ phòng và thành viên đầu tiên', () async {
      final result = await create('an', {'color': 'black', 'timeMinutes': 15});

      expect(result.status, 201);
      final room = roomOf(result);
      expect(room['roomCode'], hasLength(6));
      expect(room['hostUserId'], 'an');
      expect(room['timeControlSeconds'], 900);
      expect(room.containsKey('passwordHash'), isFalse);
      final member = stack.members.store.values.single;
      expect(member.userId, 'an');
      expect(member.role, RoomMemberRole.black);
    });

    test('kiểm tra tên, mật khẩu phòng riêng tư và thời gian', () async {
      expect((await create('an', {'name': 'abc'})).status, 400);
      expect((await create('an', {'type': 'private'})).status, 400);
      expect((await create('an', {'timeMinutes': 7})).status, 400);
      expect((await create('an', {'timeMinutes': null})).status, 201);
    });

    test('đang ở phòng khác thì không tạo được', () async {
      await create('an');

      final again = await create('an');

      expect(again.status, 409);
      expect(again.errorCode, 'ALREADY_IN_ROOM');
    });

    test('mã trùng thì tự sinh mã khác', () async {
      final codes = ['AAAAAA', 'AAAAAA', 'BBBBBB'];
      final service = RoomService(
        roomRepository: stack.rooms,
        roomMemberRepository: stack.members,
        roomBoardCache: stack.cache,
        matchHistoryService: stack.roomService.matchHistoryService,
        codeGenerator: () => codes.removeAt(0),
      );

      final first = await service.createRoom(
        'an',
        const CreateRoomRequest(name: 'Phòng thứ nhất'),
      );
      final second = await service.createRoom(
        'binh',
        const CreateRoomRequest(name: 'Phòng thứ hai'),
      );

      expect(first.room.roomCode, 'AAAAAA');
      expect(second.room.roomCode, 'BBBBBB');
    });
  });

  group('MC 35 - danh sách và vào phòng', () {
    test('chỉ hiện phòng công khai, tìm và lọc được', () async {
      await create('an', {'name': 'Cờ nhanh', 'timeMinutes': 5});
      await create('binh', {'type': 'private', 'password': 'bimat'});

      Future<List<dynamic>> list(String query) async => (await stack.request(
            'GET',
            '/api/rooms$query',
            userId: 'chi',
          ))
              .body['rooms'] as List<dynamic>;

      expect(await list(''), hasLength(1));
      expect(await list('?search=nhanh'), hasLength(1));
      expect(await list('?search=khong-co'), isEmpty);
      expect(await list('?timeMinutes=10'), isEmpty);
      expect(await list('?status=waiting'), hasLength(1));
    });

    test('phòng riêng tư cần đúng mật khẩu; đủ hai người thì full', () async {
      final room = roomOf(
        await create('an', {'type': 'private', 'password': 'bimat'}),
      );
      final code = room['roomCode'] as String;

      expect((await join('binh', code, 'sai')).errorCode, 'WRONG_PASSWORD');
      final joined = await join('binh', code.toLowerCase(), 'bimat');

      expect(joined.status, 200);
      expect(roomOf(joined)['status'], 'full');
      expect((await join('chi', code, 'bimat')).errorCode, 'ROOM_FULL');
      expect((await join('chi', 'ZZZZZZ')).errorCode, 'ROOM_NOT_FOUND');
    });

    test('hai người cùng vào chỗ cuối thì chỉ một người vào được', () async {
      final code = roomOf(await create('an'))['roomCode'] as String;

      final results = await Future.wait([
        join('binh', code),
        join('chi', code),
      ]);

      expect(results.map((r) => r.status).toList()..sort(), [200, 409]);
      expect(stack.members.store, hasLength(2));
    });

    test('từ chối khi đang thi đấu, phòng đã đóng, đang ở phòng khác',
        () async {
      final roomId = await stack.startGame('an', 'binh');
      final code = stack.rooms.store[roomId]!.roomCode;
      expect((await join('chi', code)).errorCode, 'ROOM_PLAYING');

      final mine = roomOf(await create('chi'))['roomCode'] as String;
      expect((await join('an', mine)).errorCode, 'ALREADY_IN_ROOM');

      await stack.rooms.updateStatus(roomId, RoomStatus.closed);
      stack.addUser('dung');
      expect((await join('dung', code)).errorCode, 'ROOM_CLOSED');
    });
  });

  group('MC 36 - rời phòng', () {
    test('chuyển chủ phòng, bỏ sẵn sàng, người cuối rời thì đóng', () async {
      final roomId = await stack.seatTwo('an', 'binh');
      await stack.roomService.setMemberReady(
        roomId: roomId,
        userId: 'binh',
        isReady: true,
      );
      final binh = stack.connect('binh');

      await stack.request('POST', '/api/rooms/$roomId/leave', userId: 'an');

      final left = await eventData(binh, 'room:member_left');
      expect(left['hostUserId'], 'binh');
      expect(left['status'], 'waiting');
      expect(stack.members.store.values.single.isReady, isFalse);

      await stack.request('POST', '/api/rooms/$roomId/leave', userId: 'binh');
      expect(stack.rooms.store[roomId]!.status, RoomStatus.closed);
    });

    test('rời khi đang đấu thì đối thủ thắng', () async {
      final roomId = await stack.startGame('an', 'binh');
      final binh = stack.connect('binh');

      await stack.request('POST', '/api/rooms/$roomId/leave', userId: 'an');

      final ended = await eventData(binh, 'game:ended');
      expect(ended['winnerSide'], 'black');
      expect(ended['endReason'], 'resign');
      expect(
        stack.matches.store.values.single.result,
        MatchResult.blackWin,
      );
    });

    test('phòng một người không hoạt động 30 phút thì tự đóng', () async {
      final room = roomOf(await create('an'));
      final an = stack.connect('an');

      stack.clock.advance(const Duration(minutes: 29));
      await stack.hub.closeIdleRooms();
      expect(stack.rooms.store[room['id']]!.status, RoomStatus.waiting);

      stack.clock.advance(const Duration(minutes: 1));
      await stack.hub.closeIdleRooms();
      expect(stack.rooms.store[room['id']]!.status, RoomStatus.closed);
      expect((await eventData(an, 'room:closed'))['reason'], 'idle');
    });
  });
}
