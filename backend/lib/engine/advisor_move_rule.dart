import '../models/chess_models.dart';
import 'piece_move_rule.dart';
import 'xiangqi_board.dart';

class AdvisorMoveRule implements PieceMoveRule {
  static final Set<BoardPosition> _blackAdvisorIntersections = {
    const BoardPosition(0, 3),
    const BoardPosition(0, 5),
    const BoardPosition(1, 4),
    const BoardPosition(2, 3),
    const BoardPosition(2, 5),
  };

  static final Set<BoardPosition> _redAdvisorIntersections = {
    const BoardPosition(7, 3),
    const BoardPosition(7, 5),
    const BoardPosition(8, 4),
    const BoardPosition(9, 3),
    const BoardPosition(9, 5),
  };

  static const List<List<int>> _diagonalOffsets = [
    [-1, -1],
    [-1, 1],
    [1, -1],
    [1, 1],
  ];

  const AdvisorMoveRule();

  @override
  PieceType get pieceType => PieceType.advisor;

  static bool isValidAdvisorIntersection(ChessSide side, BoardPosition pos) {
    final validSet = side == ChessSide.black
        ? _blackAdvisorIntersections
        : _redAdvisorIntersections;
    return validSet.contains(pos);
  }

  @override
  List<BoardPosition> getPseudoLegalTargets(
    XiangqiBoard board,
    BoardPiece piece,
  ) {
    final targets = <BoardPosition>[];
    for (final offset in _diagonalOffsets) {
      final candidate = BoardPosition(
        piece.row + offset[0],
        piece.col + offset[1],
      );
      if (!isValidAdvisorIntersection(piece.side, candidate)) {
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
    if (dr != 1 || dc != 1) {
      return false;
    }
    return isValidAdvisorIntersection(piece.side, target);
  }
}
