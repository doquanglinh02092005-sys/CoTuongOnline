import 'package:co_tuong_backend/models/match_history_model.dart';
import 'package:co_tuong_backend/models/room_model.dart';
import 'package:test/test.dart';

import 'feature_stack.dart';
import 'test_fakes.dart';

void main() {
  late FeatureStack stack;
  late FakeWebSocketChannel an;
  late FakeWebSocketChannel binh;
  late String roomId;

  Future<void> start(FeatureStack created) async {
    stack = created;
    stack.addUser('an');
    stack.addUser('binh');
    roomId = await stack.startGame('an', 'binh');
    an = stack.connect('an');
    binh = stack.connect('binh');
    for (final channel in [an, binh]) {
      channel.sendFromClient('room:join', {'roomId': roomId});
      await channel.waitForEvent('room:state_sync');
    }
  }

  Future<void> send(
    FakeWebSocketChannel channel,
    String event, [
    Map<String, dynamic> data = const {},
  ]) async {
    channel.sendFromClient(event, {'roomId': roomId, ...data});
    await settle();
  }

  setUp(() => start(FeatureStack()));
  tearDown(() => stack.dispose());

  group('MC 80 - lượt đi và ăn quân', () {
    test('nước hợp lệ đổi lượt, nước sai giữ nguyên lượt', () async {
      await send(binh, 'game:make_move', blackOut.toJson());
      expect((await eventData(binh, 'game:move_rejected'))['reasonCode'],
          'NOT_YOUR_TURN');
      expect(stack.cache.get(roomId)!.activeTurn.value, 'red');

      // Chariot onto its own soldier.
      await send(
        an,
        'game:make_move',
        {'fromRow': 9, 'fromCol': 0, 'toRow': 6, 'toCol': 0},
      );
      expect(stack.cache.get(roomId)!.activeTurn.value, 'red');

      await playMove(an, binh, roomId, redOut);
      expect(stack.cache.get(roomId)!.activeTurn.value, 'black');
    });

    test('ăn quân thì quân bị bỏ khỏi bàn và được ghi lại', () async {
      // Red cannon takes the black horse.
      an.sendFromClient('game:make_move', {
        'roomId': roomId,
        'fromRow': 7,
        'fromCol': 1,
        'toRow': 0,
        'toCol': 1,
      });
      await binh.waitForEvent('game:move_broadcast');

      expect(stack.cache.get(roomId)!.board.pieces, hasLength(31));
      expect(stack.moves.store.single.capturedPiece!['type'], 'horse');
    });
  });

  group('MC 81, MC 82 - đầu hàng và hòa', () {
    test('đầu hàng thì đối thủ thắng, chỉ ghi một kết quả', () async {
      await send(an, 'game:resign');
      await send(binh, 'game:resign');

      final ended = await eventData(an, 'game:ended');
      expect(ended['winnerSide'], 'black');
      expect(await eventData(binh, 'game:ended'), ended);
      final match = stack.matches.store.values.single;
      expect(match.result, MatchResult.blackWin);
      expect(match.endReason, MatchEndReason.resign);
      expect(match.endedAt, isNotNull);
      expect(stack.rooms.store[roomId]!.status, RoomStatus.finished);
    });

    test('đồng ý hòa thì ván hòa', () async {
      await send(an, 'game:draw_offer');
      expect((await eventData(binh, 'game:draw_offered'))['fromSide'], 'red');

      await send(binh, 'game:draw_respond', {'accept': true});

      expect((await eventData(an, 'game:ended'))['endReason'], 'agreed_draw');
      expect(stack.matches.store.values.single.result, MatchResult.draw);
    });

    test('đối thủ đi nước tiếp là từ chối; 5 nước sau mới xin lại', () async {
      await playMove(an, binh, roomId, redOut);
      await send(an, 'game:draw_offer');
      await playMove(binh, an, roomId, blackOut);

      expect((await eventData(an, 'game:draw_declined'))['reason'],
          'opponent_moved');
      await send(an, 'game:draw_offer');
      expect((await eventData(an, 'hub:error'))['code'], 'DRAW_OFFER_TOO_SOON');
    });

    test('đề nghị hòa hết hạn thì chơi tiếp', () async {
      await stack.dispose();
      await start(
        FeatureStack(requestTimeout: const Duration(milliseconds: 100)),
      );

      await send(an, 'game:draw_offer');

      expect((await eventData(binh, 'game:draw_declined'))['reason'], 'expired');
      expect(stack.cache.get(roomId)!.status, 'playing');
    });

    test('người ngoài ván không dùng được', () async {
      stack.addUser('chi');

      final result = await stack.request(
        'POST',
        '/api/rooms/$roomId/resign',
        userId: 'chi',
      );

      expect(result.status, 403);
    });

    test('lặp thế cờ 3 lần thì hòa', () async {
      for (var round = 0; round < 2; round++) {
        await playMove(an, binh, roomId, redOut);
        await playMove(binh, an, roomId, blackOut);
        await playMove(an, binh, roomId, redBack);
        await playMove(binh, an, roomId, blackBack);
      }

      final ended = await eventData(an, 'game:ended');
      expect(ended['endReason'], 'repetition');
      expect(stack.matches.store.values.single.result, MatchResult.draw);
    });
  });

  group('MC 83, MC 84 - lưu, tải và xóa ván', () {
    Future<String> saveGame() async {
      await send(an, 'game:save_request');
      await send(binh, 'game:save_respond', {'accept': true});
      await an.waitForEvent('game:paused');
      return stack.savedGames.store.keys.single;
    }

    Future<List<dynamic>> listOf(String userId) async => (await stack.request(
          'GET',
          '/api/saved-games',
          userId: userId,
        ))
            .body['games'] as List<dynamic>;

    test('lưu cần đối thủ đồng ý, tải lại đúng bàn cờ và lượt', () async {
      await playMove(an, binh, roomId, redOut);
      final before = stack.cache.get(roomId)!.board.positionKey(
            stack.cache.get(roomId)!.activeTurn,
          );

      await send(an, 'game:save_request');
      expect(stack.savedGames.store, isEmpty);
      await send(binh, 'game:save_respond', {'accept': true});
      expect(stack.cache.get(roomId), isNull);
      final gameId = stack.savedGames.store.keys.single;

      await send(an, 'game:load_request', {'savedGameId': gameId});
      await send(binh, 'game:load_respond', {'accept': true});
      await an.waitForEvent('game:loaded');

      final state = stack.cache.get(roomId)!;
      expect(state.board.positionKey(state.activeTurn), before);
      expect(state.moveCount, 1);
      expect(state.matchId, gameId);
      expect(stack.savedGames.store, isEmpty);
    });

    test('thiếu một người chơi cũ thì không tải được', () async {
      final gameId = await saveGame();
      await binh.disconnectFromClient();
      await settle();

      await send(an, 'game:load_request', {'savedGameId': gameId});

      expect((await eventData(an, 'hub:error'))['code'], 'PLAYER_MISSING');
    });

    test('xóa chỉ bỏ khỏi danh sách của mình; người lạ nhận 404', () async {
      final gameId = await saveGame();
      stack.addUser('chi');

      final stranger = await stack.request(
        'DELETE',
        '/api/saved-games/$gameId',
        userId: 'chi',
      );
      expect(stranger.status, 404);

      await stack.request('DELETE', '/api/saved-games/$gameId', userId: 'an');
      expect(await listOf('an'), isEmpty);
      expect(await listOf('binh'), hasLength(1));
    });

    test('lưu lại cùng ván thì ghi đè; ván xong chỉ xem lại', () async {
      final gameId = await saveGame();
      await send(an, 'game:load_request', {'savedGameId': gameId});
      await send(binh, 'game:load_respond', {'accept': true});
      await playMove(an, binh, roomId, redOut);
      await send(an, 'game:save_request');
      await send(binh, 'game:save_respond', {'accept': true});
      expect(stack.savedGames.store, hasLength(1));
      expect(stack.savedGames.store[gameId]!.moveCount, 1);

      await send(an, 'game:load_request', {'savedGameId': gameId});
      await send(binh, 'game:load_respond', {'accept': true});
      await send(binh, 'game:resign');

      final detail = await stack.request(
        'GET',
        '/api/saved-games/$gameId',
        userId: 'an',
      );
      expect(detail.body['status'], 'finished');
      expect(detail.body['moves'], hasLength(1));
      await send(an, 'game:load_request', {'savedGameId': gameId});
      expect(
        (await eventData(an, 'hub:error'))['code'],
        'GAME_ALREADY_FINISHED',
      );
    });
  });
}
