import 'package:co_tuong_backend/engine/check_evaluator.dart';
import 'package:co_tuong_backend/engine/move_validator.dart';
import 'package:co_tuong_backend/engine/piece_rule_registry.dart';
import 'package:co_tuong_backend/engine/xiangqi_board.dart';
import 'package:co_tuong_backend/models/chess_models.dart';
import 'package:test/test.dart';

BoardPiece red(PieceType type, int row, int col) =>
    BoardPiece(type: type, side: ChessSide.red, row: row, col: col);

BoardPiece black(PieceType type, int row, int col) =>
    BoardPiece(type: type, side: ChessSide.black, row: row, col: col);

/// Bàn cờ có hai Tướng đặt lệch cột để không lộ mặt nhau.
XiangqiBoard boardWith(List<BoardPiece> pieces) {
  return XiangqiBoard.fromPieces([
    red(PieceType.general, 9, 3),
    black(PieceType.general, 0, 5),
    ...pieces,
  ]);
}

Set<BoardPosition> movesAt(XiangqiBoard board, int row, int col) =>
    MoveValidator().getLegalMoves(board, row, col).toSet();

Set<BoardPosition> positions(List<List<int>> list) =>
    list.map((p) => BoardPosition(p[0], p[1])).toSet();

MoveValidationResult tryMove(
  XiangqiBoard board,
  List<int> from,
  List<int> to, {
  ChessSide turn = ChessSide.red,
}) {
  return MoveValidator().validateMove(
    board,
    ChessMove(fromRow: from[0], fromCol: from[1], toRow: to[0], toCol: to[1]),
    activeTurn: turn,
  );
}

/// Đếm số thế cờ sau [depth] nước, dùng để đối chiếu toàn bộ luật.
int perft(MoveValidator validator, XiangqiBoard board, ChessSide turn, int depth) {
  if (depth == 0) {
    return 1;
  }
  var total = 0;
  for (final piece in board.piecesOf(turn)) {
    final targets = validator.getLegalMoves(
      board,
      piece.row,
      piece.col,
      activeTurn: turn,
    );
    for (final target in targets) {
      final next = board.applyMove(
        ChessMove(
          fromRow: piece.row,
          fromCol: piece.col,
          toRow: target.row,
          toCol: target.col,
        ),
      );
      total += perft(validator, next, turn.opposite, depth - 1);
    }
  }
  return total;
}

void main() {
  group('MC-23 - Mã', () {
    test('đi chữ L, tối đa 8 vị trí', () {
      final board = boardWith([red(PieceType.horse, 5, 4)]);
      expect(
        movesAt(board, 5, 4),
        equals(positions([
          [3, 3], [3, 5], [7, 3], [7, 5], [4, 2], [6, 2], [4, 6], [6, 6],
        ])),
      );
      expect(tryMove(board, [5, 4], [4, 4]).reasonCode, 'ILLEGAL_PIECE_MOVE');
    });

    test('bị cản chân thì không đi được hướng đó', () {
      final board = boardWith([
        red(PieceType.horse, 5, 4),
        red(PieceType.soldier, 4, 4),
      ]);
      expect(
        movesAt(board, 5, 4),
        equals(positions([
          [7, 3], [7, 5], [4, 2], [6, 2], [4, 6], [6, 6],
        ])),
      );
    });

    test('ăn quân đối phương, không ăn quân mình', () {
      final board = boardWith([
        red(PieceType.horse, 5, 4),
        red(PieceType.soldier, 3, 3),
        black(PieceType.soldier, 3, 5),
      ]);
      final capture = tryMove(board, [5, 4], [3, 5]);
      expect(capture.isValid, isTrue);
      expect(capture.capturedPiece?.type, PieceType.soldier);
      expect(
        tryMove(board, [5, 4], [3, 3]).reasonCode,
        'CANNOT_CAPTURE_FRIENDLY',
      );
    });

    test('không được đi nếu làm Tướng mình bị chiếu', () {
      final board = boardWith([
        red(PieceType.horse, 5, 3),
        black(PieceType.chariot, 2, 3),
      ]);
      expect(movesAt(board, 5, 3), isEmpty);
      expect(tryMove(board, [5, 3], [3, 4]).reasonCode, 'SELF_CHECK');
    });
  });

  group('MC-24 - Tượng', () {
    test('đi chéo 2 giao điểm', () {
      final board = boardWith([red(PieceType.elephant, 7, 4)]);
      expect(
        movesAt(board, 7, 4),
        equals(positions([
          [5, 2], [5, 6], [9, 2], [9, 6],
        ])),
      );
      expect(tryMove(board, [7, 4], [6, 5]).reasonCode, 'ILLEGAL_PIECE_MOVE');
    });

    test('không được qua sông', () {
      final redBoard = boardWith([red(PieceType.elephant, 5, 2)]);
      expect(movesAt(redBoard, 5, 2), equals(positions([[7, 0], [7, 4]])));

      final blackBoard = boardWith([black(PieceType.elephant, 4, 2)]);
      expect(movesAt(blackBoard, 4, 2), equals(positions([[2, 0], [2, 4]])));
    });

    test('bị cản mắt thì không đi được hướng đó', () {
      final board = boardWith([
        red(PieceType.elephant, 7, 4),
        red(PieceType.soldier, 6, 3),
      ]);
      expect(
        movesAt(board, 7, 4),
        equals(positions([
          [5, 6], [9, 2], [9, 6],
        ])),
      );
    });

    test('ăn được quân đối phương ở đích', () {
      final board = boardWith([
        red(PieceType.elephant, 7, 4),
        black(PieceType.soldier, 5, 6),
      ]);
      final capture = tryMove(board, [7, 4], [5, 6]);
      expect(capture.isValid, isTrue);
      expect(capture.capturedPiece?.type, PieceType.soldier);
    });

    test('không được đi nếu làm Tướng mình bị chiếu', () {
      final board = XiangqiBoard.fromPieces([
        red(PieceType.general, 9, 4),
        black(PieceType.general, 0, 5),
        red(PieceType.elephant, 7, 4),
        black(PieceType.chariot, 2, 4),
      ]);
      expect(movesAt(board, 7, 4), isEmpty);
      expect(tryMove(board, [7, 4], [5, 2]).reasonCode, 'SELF_CHECK');
    });
  });

  group('MC-25 - Xe', () {
    test('đi ngang dọc số giao điểm tùy ý', () {
      final board = boardWith([red(PieceType.chariot, 5, 4)]);
      expect(movesAt(board, 5, 4).length, 17);
      expect(tryMove(board, [5, 4], [4, 5]).reasonCode, 'ILLEGAL_PIECE_MOVE');
    });

    test('không nhảy quân, chỉ ăn quân địch đầu tiên', () {
      final board = boardWith([
        red(PieceType.chariot, 5, 4),
        black(PieceType.soldier, 3, 4),
        red(PieceType.soldier, 5, 2),
      ]);
      final moves = movesAt(board, 5, 4);
      expect(moves, contains(const BoardPosition(3, 4)));
      expect(moves, contains(const BoardPosition(5, 3)));
      expect(moves, isNot(contains(const BoardPosition(2, 4))));
      expect(moves, isNot(contains(const BoardPosition(5, 2))));
      expect(moves, isNot(contains(const BoardPosition(5, 1))));
    });

    test('đang bị ghim thì chỉ đi dọc đường ghim', () {
      final board = XiangqiBoard.fromPieces([
        red(PieceType.general, 9, 4),
        black(PieceType.general, 0, 5),
        red(PieceType.chariot, 5, 4),
        black(PieceType.chariot, 2, 4),
      ]);
      expect(
        movesAt(board, 5, 4),
        equals(positions([
          [4, 4], [3, 4], [2, 4], [6, 4], [7, 4], [8, 4],
        ])),
      );
      expect(tryMove(board, [5, 4], [5, 0]).reasonCode, 'SELF_CHECK');
    });
  });

  group('MC-26 - Pháo', () {
    test('ăn quân khi có đúng một ngòi', () {
      final board = boardWith([
        red(PieceType.cannon, 5, 4),
        black(PieceType.soldier, 3, 4),
        black(PieceType.horse, 1, 4),
      ]);
      final moves = movesAt(board, 5, 4);
      expect(moves, contains(const BoardPosition(4, 4)));
      expect(moves, contains(const BoardPosition(1, 4)));
      expect(moves, isNot(contains(const BoardPosition(3, 4))));
      expect(moves, isNot(contains(const BoardPosition(2, 4))));
      expect(moves, isNot(contains(const BoardPosition(0, 4))));
    });

    test('không ăn được khi thiếu ngòi hoặc thừa ngòi', () {
      final noScreen = boardWith([
        red(PieceType.cannon, 5, 4),
        black(PieceType.soldier, 3, 4),
      ]);
      expect(
        tryMove(noScreen, [5, 4], [3, 4]).reasonCode,
        'ILLEGAL_PIECE_MOVE',
      );

      final twoScreens = boardWith([
        red(PieceType.cannon, 5, 4),
        red(PieceType.soldier, 4, 4),
        black(PieceType.soldier, 3, 4),
        black(PieceType.horse, 1, 4),
      ]);
      expect(tryMove(twoScreens, [5, 4], [3, 4]).isValid, isTrue);
      expect(
        tryMove(twoScreens, [5, 4], [1, 4]).reasonCode,
        'ILLEGAL_PIECE_MOVE',
      );
    });

    test('chiếu Tướng chỉ khi có ngòi', () {
      final evaluator = CheckEvaluator(PieceRuleRegistry.assignedDefaults());
      final pieces = [
        red(PieceType.general, 9, 4),
        black(PieceType.general, 0, 5),
        black(PieceType.cannon, 2, 4),
      ];
      final open = XiangqiBoard.fromPieces(pieces);
      expect(evaluator.isInCheck(open, ChessSide.red), isFalse);

      final screened = XiangqiBoard.fromPieces([
        ...pieces,
        red(PieceType.advisor, 8, 4),
      ]);
      expect(evaluator.isInCheck(screened, ChessSide.red), isTrue);
    });

    test('đang bị ghim thì không rời đường ghim', () {
      final board = XiangqiBoard.fromPieces([
        red(PieceType.general, 9, 4),
        black(PieceType.general, 0, 5),
        red(PieceType.cannon, 5, 4),
        black(PieceType.chariot, 2, 4),
      ]);
      expect(
        movesAt(board, 5, 4),
        equals(positions([
          [4, 4], [3, 4], [6, 4], [7, 4], [8, 4],
        ])),
      );
    });
  });

  group('MC-27 - Tốt', () {
    test('chưa qua sông chỉ đi thẳng', () {
      final board = boardWith([red(PieceType.soldier, 6, 4)]);
      expect(movesAt(board, 6, 4), equals(positions([[5, 4]])));

      final blackBoard = boardWith([black(PieceType.soldier, 3, 4)]);
      expect(movesAt(blackBoard, 3, 4), equals(positions([[4, 4]])));
    });

    test('qua sông đi thẳng hoặc ngang, không đi lùi', () {
      final board = boardWith([red(PieceType.soldier, 4, 4)]);
      expect(
        movesAt(board, 4, 4),
        equals(positions([
          [3, 4], [4, 3], [4, 5],
        ])),
      );
      expect(tryMove(board, [4, 4], [5, 4]).reasonCode, 'ILLEGAL_PIECE_MOVE');

      final blackBoard = boardWith([black(PieceType.soldier, 5, 4)]);
      expect(
        movesAt(blackBoard, 5, 4),
        equals(positions([
          [6, 4], [5, 3], [5, 5],
        ])),
      );
    });

    test('ở hàng cuối chỉ còn đi ngang', () {
      final board = boardWith([red(PieceType.soldier, 0, 2)]);
      expect(movesAt(board, 0, 2), equals(positions([[0, 1], [0, 3]])));
    });

    test('ăn thẳng được, chưa qua sông không ăn ngang', () {
      final board = boardWith([
        red(PieceType.soldier, 6, 4),
        black(PieceType.chariot, 5, 4),
        black(PieceType.horse, 6, 3),
      ]);
      final capture = tryMove(board, [6, 4], [5, 4]);
      expect(capture.isValid, isTrue);
      expect(capture.capturedPiece?.type, PieceType.chariot);
      expect(tryMove(board, [6, 4], [6, 3]).reasonCode, 'ILLEGAL_PIECE_MOVE');
    });

    test('không được đi ngang nếu làm hở Tướng', () {
      final board = XiangqiBoard.fromPieces([
        red(PieceType.general, 9, 4),
        black(PieceType.general, 0, 5),
        red(PieceType.soldier, 4, 4),
        black(PieceType.chariot, 2, 4),
      ]);
      expect(movesAt(board, 4, 4), equals(positions([[3, 4]])));
    });
  });

  group('MC-23 đến MC-27 - luật chung', () {
    test('không quân nào được làm hai Tướng lộ mặt', () {
      final cases = <PieceType, int>{
        PieceType.horse: 5,
        PieceType.elephant: 7,
        PieceType.chariot: 5,
        PieceType.cannon: 5,
        PieceType.soldier: 4,
      };
      cases.forEach((type, row) {
        final board = XiangqiBoard.fromPieces([
          red(PieceType.general, 9, 4),
          black(PieceType.general, 0, 4),
          red(type, row, 4),
        ]);
        expect(
          movesAt(board, row, 4).every((target) => target.col == 4),
          isTrue,
          reason: type.value,
        );
      });
    });

    test('số nước đi từ thế khai cuộc đúng chuẩn cờ tướng', () {
      final validator = MoveValidator();
      final initial = XiangqiBoard.initial();
      expect(perft(validator, initial, ChessSide.red, 1), 44);
      expect(perft(validator, initial, ChessSide.red, 2), 1920);
    });
  });
}
