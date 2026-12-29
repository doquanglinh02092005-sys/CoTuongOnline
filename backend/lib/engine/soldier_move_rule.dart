import '../models/chess_models.dart';
import 'piece_move_rule.dart';
import 'xiangqi_board.dart';

/// MC-27: Tốt chỉ tiến, qua sông mới được đi ngang.
class SoldierMoveRule implements PieceMoveRule {
  const SoldierMoveRule();

  @override
  PieceType get pieceType => PieceType.soldier;

  /// Đỏ tiến lên (row giảm), Đen tiến xuống (row tăng).
  static int _forward(ChessSide side) => side == ChessSide.red ? -1 : 1;

  static bool _hasCrossedRiver(BoardPiece piece) {
    return piece.side == ChessSide.red ? piece.row <= 4 : piece.row >= 5;
  }

  @override
  List<BoardPosition> getPseudoLegalTargets(
    XiangqiBoard board,
    BoardPiece piece,
  ) {
    final offsets = [
      [_forward(piece.side), 0],
      if (_hasCrossedRiver(piece)) ...[
        [0, -1],
        [0, 1],
      ],
    ];
    final targets = <BoardPosition>[];
    for (final offset in offsets) {
      final row = piece.row + offset[0];
      final col = piece.col + offset[1];
      if (!XiangqiBoard.isWithinBounds(row, col)) {
        continue;
      }
      final occupant = board.pieceAt(row, col);
      if (occupant != null && occupant.side == piece.side) {
        continue;
      }
      targets.add(BoardPosition(row, col));
    }
    return targets;
  }

  @override
  bool canAttackSquare(
    XiangqiBoard board,
    BoardPiece piece,
    BoardPosition target,
  ) {
    final dr = target.row - piece.row;
    final dc = (target.col - piece.col).abs();
    if (dr == _forward(piece.side) && dc == 0) {
      return true;
    }
    return _hasCrossedRiver(piece) && dr == 0 && dc == 1;
  }
}
