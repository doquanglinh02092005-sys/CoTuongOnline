import '../models/chess_models.dart';
import 'piece_move_rule.dart';
import 'xiangqi_board.dart';

class GeneralMoveRule implements PieceMoveRule {
  static const List<List<int>> _orthogonalOffsets = [
    [-1, 0],
    [1, 0],
    [0, -1],
    [0, 1],
  ];

  const GeneralMoveRule();

  @override
  PieceType get pieceType => PieceType.general;

  @override
  List<BoardPosition> getPseudoLegalTargets(
    XiangqiBoard board,
    BoardPiece piece,
  ) {
    final targets = <BoardPosition>[];
    for (final offset in _orthogonalOffsets) {
      final targetRow = piece.row + offset[0];
      final targetCol = piece.col + offset[1];
      if (!XiangqiBoard.isInsidePalace(piece.side, targetRow, targetCol)) {
        continue;
      }
      final occupant = board.pieceAt(targetRow, targetCol);
      if (occupant != null && occupant.side == piece.side) {
        continue;
      }
      targets.add(BoardPosition(targetRow, targetCol));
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
    if (dr + dc != 1) {
      return false;
    }
    return XiangqiBoard.isInsidePalace(piece.side, target.row, target.col);
  }
}
