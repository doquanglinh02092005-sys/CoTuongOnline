import 'package:co_tuong/game/bot_engine.dart';
import 'package:co_tuong/game/xiangqi_rules.dart';
import 'package:co_tuong/models/chess_piece.dart';
import 'package:flutter_test/flutter_test.dart';

List<int> boardOf(Map<(int, int), int> pieces) {
  final board = List<int>.filled(90, 0);
  pieces.forEach((at, piece) => board[at.$1 * 9 + at.$2] = piece);
  return board;
}

Set<(int, int)> targets(List<int> board, int row, int col) => {
  for (final t in XiangqiRules.legalTargets(board, row * 9 + col))
    (t ~/ 9, t % 9),
};

int perft(List<int> board, bool red, int depth) {
  if (depth == 0) return 1;
  var count = 0;
  for (final m in XiangqiRules.legalMoves(board, red)) {
    final next = List<int>.of(board);
    next[m.to] = next[m.from];
    next[m.from] = 0;
    count += perft(next, !red, depth - 1);
  }
  return count;
}

void main() {
  final start = XiangqiRules.toBoard(ChessPiece.initialPieces());

  test('số nước đi khớp giá trị perft chuẩn của cờ tướng', () {
    expect(perft(start, true, 1), 44);
    expect(perft(start, true, 2), 1920);
    expect(perft(start, true, 3), 79666);
  });

  test('mã bị cản chân, tượng không qua sông và bị cản mắt', () {
    final board = boardOf({
      (9, 4): PieceType.king,
      (0, 3): -PieceType.king,
      (5, 2): PieceType.elephant,
      (6, 3): PieceType.pawn,
      (7, 7): PieceType.horse,
      (6, 7): PieceType.pawn,
    });
    expect(targets(board, 5, 2), {(7, 0)});
    expect(targets(board, 7, 7), {(6, 5), (8, 5), (9, 6), (9, 8)});
  });

  test('không được để hai Tướng đối mặt', () {
    final board = boardOf({
      (9, 4): PieceType.king,
      (0, 4): -PieceType.king,
      (5, 4): PieceType.rook,
    });
    expect(targets(board, 5, 4).every((t) => t.$2 == 4), isTrue);
  });

  test('nhận ra chiếu bí', () {
    final board = boardOf({
      (9, 4): PieceType.king,
      (0, 3): -PieceType.king,
      (0, 8): PieceType.rook,
      (1, 7): PieceType.rook,
    });
    expect(XiangqiRules.isInCheck(board, false), isTrue);
    expect(XiangqiRules.hasLegalMove(board, false), isFalse);
  });

  test(
    'bot mọi mức độ luôn đi nước hợp lệ, mức khó ăn quân được cho',
    () async {
      for (final level in BotLevel.values) {
        final move = await LocalBotEngine().chooseMove(start, false, level);
        expect(XiangqiRules.legalMoves(start, false), contains(move));
      }
      final board = boardOf({
        (9, 4): PieceType.king,
        (0, 3): -PieceType.king,
        (5, 0): PieceType.rook,
        (5, 8): -PieceType.rook,
      });
      expect(
        await LocalBotEngine().chooseMove(board, true, BotLevel.hard),
        const Move(5, 0, 5, 8),
      );
    },
  );
}
