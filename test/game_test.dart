import 'package:co_tuong/game/bot_engine.dart';
import 'package:co_tuong/game/game_controller.dart';
import 'package:co_tuong/game/xiangqi_rules.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Bot luôn đi nước hợp lệ đầu tiên.
class FirstMoveBot implements BotEngine {
  @override
  Future<Move?> chooseMove(List<int> board, bool red, BotLevel level) async =>
      XiangqiRules.legalMoves(board, red).first;
}

void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  LocalGameController botGame({bool red = true}) => LocalGameController(
    minutes: 5,
    prefs: prefs,
    botLevel: BotLevel.easy,
    humanIsRed: red,
    engine: FirstMoveBot(),
  );

  test('khóa bàn cờ khi máy nghĩ, đi lại lùi hai nước', () {
    fakeAsync((async) {
      final game = botGame();
      game.tapSquare(9, 1);
      game.tapSquare(7, 2);
      expect(game.botThinking, isTrue);
      expect(game.canMove, isFalse);
      expect(game.canUndo, isFalse);

      async.elapse(const Duration(seconds: 1));
      expect(game.moves, hasLength(2));
      expect(game.canMove, isTrue);

      game.undo();
      expect(game.moves, isEmpty);
      expect(game.pieces, hasLength(32));

      game.requestHint();
      async.flushMicrotasks();
      expect(game.hint, isNotNull);
      game.dispose();
    });
  });

  test('cầm quân đen thì máy đi trước', () {
    fakeAsync((async) {
      final game = botGame(red: false);
      expect(game.canMove, isFalse);
      async.elapse(const Duration(seconds: 1));
      expect(game.moves, hasLength(1));
      expect(game.canMove, isTrue);
      expect(game.canUndo, isFalse);
      game.dispose();
    });
  });

  test('F5 giữ nguyên bàn cờ, lượt, đồng hồ và vẫn hoàn tác được', () async {
    final game = LocalGameController(minutes: 5, prefs: prefs);
    game.tapSquare(9, 1);
    game.tapSquare(7, 2);
    game.tapSquare(0, 1);
    game.tapSquare(2, 2);
    game.dispose();

    final again = LocalGameController.restore(prefs)!;
    expect(again.moves, hasLength(2));
    expect(again.redTurn, isTrue);
    expect(again.pieceAt(2, 2)?.name, '馬');
    again.undo();
    expect(again.moves, hasLength(1));
    again.discard();
    again.dispose();
    expect(LocalGameController.restore(prefs), isNull);
  });

  test('đầu hàng kết thúc ván và xóa ván đã lưu', () {
    final game = botGame();
    game.resign();
    expect(game.result!.redWon, isFalse);
    expect(game.canMove, isFalse);
    expect(LocalGameController.restore(prefs), isNull);
    game.dispose();
  });
}
