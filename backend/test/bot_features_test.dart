import 'package:co_tuong_backend/engine/bot_engine.dart';
import 'package:co_tuong_backend/engine/xiangqi_board.dart';
import 'package:co_tuong_backend/models/chess_models.dart';
import 'package:test/test.dart';

import 'feature_stack.dart';

void main() {
  late FeatureStack stack;

  setUp(() {
    stack = FeatureStack();
    stack.addUser('an');
    stack.addUser('binh');
  });
  tearDown(() => stack.dispose());

  Future<ApiResult> create([Map<String, dynamic> body = const {}]) =>
      stack.request(
        'POST',
        '/api/bot-games',
        userId: 'an',
        body: {'level': 'medium', 'timeMinutes': 5, ...body},
      );

  Future<ApiResult> post(
    String gameId,
    String action, [
    Map<String, dynamic>? body,
  ]) =>
      stack.request(
        'POST',
        '/api/bot-games/$gameId/$action',
        userId: 'an',
        body: body,
      );

  Future<String> newGame([Map<String, dynamic> body = const {}]) async =>
      (await create(body)).body['id'] as String;

  group('MC 108 - đấu với máy', () {
    test('cầm Đen thì máy đi trước', () async {
      stack.botReplies.add(redOut);

      final result = await create({'color': 'black'});

      expect(result.status, 201);
      expect(result.body['botMove'], redOut.toJson());
      expect(result.body['activeTurn'], 'black');
      expect(result.body['opponent'], 'bot');
    });

    test('nước sai bị từ chối, nước đúng được máy đáp lại', () async {
      final id = await newGame();
      stack.botReplies.add(blackOut);

      final wrong = await post(id, 'moves', {
        'fromRow': 9,
        'fromCol': 0,
        'toRow': 6,
        'toCol': 0,
      });
      expect(wrong.status, 422);

      final result = await post(id, 'moves', redOut.toJson());
      expect(result.body['botMove'], blackOut.toJson());
      expect(result.body['moveCount'], 2);
      expect(result.body['isCheck'], isFalse);
    });

    test('đang ở phòng khác thì không tạo được', () async {
      await stack.seatTwo('an', 'binh');

      expect((await create()).errorCode, 'ALREADY_IN_ROOM');
    });

    test('đồng hồ máy chạy khi nghĩ, hết giờ thì máy thua', () async {
      final id = await newGame();
      stack.botThinking = const Duration(minutes: 6);
      stack.botReplies.add(blackOut);

      final result = await post(id, 'moves', redOut.toJson());

      expect(result.body['status'], 'finished');
      expect(result.body['endReason'], 'timeout');
      expect(result.body['result'], 'win');
    });

    test('người chơi hết giờ thì thua', () async {
      final id = await newGame();
      stack.clock.advance(const Duration(minutes: 5, seconds: 1));

      await stack.botGames.expireClocks();

      final game = stack.botGameStore.store[id]!;
      expect(game.endReason, 'timeout');
      expect(game.winnerSide, 'black');
    });

    test('máy chọn được nước hợp lệ ở cả 3 mức', () {
      final engine = BotEngine();
      final board = XiangqiBoard.initial();
      final legal = engine.legalMoves(board, ChessSide.red);
      for (final level in BotLevel.values) {
        final move = engine.chooseMove(
          board,
          ChessSide.red,
          level,
          budget: const Duration(seconds: 1),
        )!;
        expect(
          legal.any(
            (item) => item.from == move.from && item.to == move.to,
          ),
          isTrue,
          reason: level.name,
        );
      }
      expect(legal, hasLength(44));
    });
  });

  group('MC 132 - tạm dừng và chơi tiếp', () {
    test('tạm dừng thì đồng hồ dừng, chơi tiếp đúng như cũ', () async {
      final id = await newGame();
      stack.clock.advance(const Duration(seconds: 30));
      await post(id, 'pause');
      stack.clock.advance(const Duration(hours: 1));

      final resumed = await post(id, 'resume');

      expect(resumed.body['status'], 'active');
      expect((resumed.body['clocks'] as Map)['redRemainingMs'], 270000);
    });

    test('chỉ một ván dở; tạo mới thì hỏi bỏ ván cũ', () async {
      final first = await newGame();

      final again = await create();
      expect(again.errorCode, 'BOT_GAME_UNFINISHED');

      final replaced = await create({'discardExisting': true});
      expect(replaced.status, 201);
      expect(stack.botGameStore.store.keys, isNot(contains(first)));
    });
  });

  group('MC 133 - đi lại và gợi ý', () {
    test('lùi một cặp nước, đếm riêng từng loại, hết lượt thì báo lỗi',
        () async {
      final id = await newGame();
      for (var i = 0; i < 3; i++) {
        stack.botReplies.add(blackOut);
        await post(id, 'moves', redOut.toJson());
        final undone = await post(id, 'undo');
        expect(undone.body['moveCount'], 0);
        expect(undone.body['undosRemaining'], 2 - i);
        expect(undone.body['hintsRemaining'], 3);
        expect(undone.body['assisted'], isTrue);
      }

      stack.botReplies.add(blackOut);
      await post(id, 'moves', redOut.toJson());
      expect((await post(id, 'undo')).errorCode, 'UNDO_LIMIT_REACHED');

      stack.botReplies.add(redBack);
      final hint = await post(id, 'hint');
      expect(hint.body['from'], {'row': 8, 'col': 0});
      expect(hint.body['to'], {'row': 9, 'col': 0});
      expect(hint.body['hintsRemaining'], 2);
    });

    test('mức Khó không có đi lại hay gợi ý', () async {
      final id = await newGame({'level': 'hard'});

      expect((await post(id, 'hint')).errorCode, 'HINT_LIMIT_REACHED');
      expect((await post(id, 'undo')).errorCode, 'UNDO_LIMIT_REACHED');
    });
  });

  group('MC 134 - thống kê', () {
    test('tính ván đã xong của chính mình, bỏ qua ván tạm dừng', () async {
      final first = await newGame();
      await post(first, 'resign');
      final second = await newGame();
      await post(second, 'pause');

      Future<Map<String, dynamic>> stats(String userId) async {
        final result = await stack.request(
          'GET',
          '/api/bot-games/stats',
          userId: userId,
        );
        return (result.body['levels'] as Map)['medium'] as Map<String, dynamic>;
      }

      final mine = await stats('an');
      expect(mine['games'], 1);
      expect(mine['losses'], 1);
      expect(mine['winRate'], 0);
      expect((await stats('binh'))['games'], 0);
    });
  });
}
