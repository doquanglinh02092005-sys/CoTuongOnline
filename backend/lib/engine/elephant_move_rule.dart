import '../models/chess_models.dart';
import 'piece_move_rule.dart';
import 'xiangqi_board.dart';

/// MC-24: Tượng đi chéo 2 giao điểm, không qua sông, bị cản mắt.
class ElephantMoveRule implements PieceMoveRule {
  static final Set<BoardPosition> _blackElephantPoints = {
    const BoardPosition(0, 2),
    const BoardPosition(0, 6),
    const BoardPosition(2, 0),
    const BoardPosition(2, 4),
    const BoardPosition(2, 8),
    const BoardPosition(4, 2),
    const BoardPosition(4, 6),
  };

  static final Set<BoardPosition> _redElephantPoints = {
    const BoardPosition(9, 2),
    const BoardPosition(9, 6),
    const BoardPosition(7, 0),
    const BoardPosition(7, 4),
    const BoardPosition(7, 8),
    const BoardPosition(5, 2),
    const BoardPosition(5, 6),
  };

  static const List<List<int>> _offsets = [
    [-2, -2],
    [-2, 2],
    [2, -2],
    [2, 2],
  ];

  const ElephantMoveRule();

  @override
  PieceType get pieceType => PieceType.elephant;

  static bool _canReach(
    XiangqiBoard board,
    BoardPiece piece,
    BoardPosition target,
  ) {
    final points = piece.side == ChessSide.black
        ? _blackElephantPoints
        : _redElephantPoints;
    final eyeRow = (piece.row + target.row) ~/ 2;
    final eyeCol = (piece.col + target.col) ~/ 2;
    return points.contains(target) && board.pieceAt(eyeRow, eyeCol) == null;
  }

  @override
  List<BoardPosition> getPseudoLegalTargets(
    XiangqiBoard board,
    BoardPiece piece,
  ) {
    final targets = <BoardPosition>[];
    for (final offset in _offsets) {
      final candidate = BoardPosition(
        piece.row + offset[0],
        piece.col + offset[1],
      );
      if (!_canReach(board, piece, candidate)) {
        continue;
      }
      final occupant = board.pieceAt(candidate.row, candidate.col);
      if (occupant != null && occupant.side == piece.side) {
        continue;
      }
      targets.add(candidate);
    }
    return targets;
  }

  @override
  bool canAttackSquare(
    XiangqiBoard board,
    BoardPiece piece,
    BoardPosition target,
  ) {
    final dr = (target.row - piece.row).abs();
    final dc = (target.col - piece.col).abs();
    return dr == 2 && dc == 2 && _canReach(board, piece, target);
  }
}
