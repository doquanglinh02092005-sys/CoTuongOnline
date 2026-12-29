import '../models/chess_models.dart';
import 'piece_move_rule.dart';
import 'straight_line.dart';
import 'xiangqi_board.dart';

/// MC-26: Pháo đi như Xe, muốn ăn quân phải có đúng một ngòi.
class CannonMoveRule implements PieceMoveRule {
  const CannonMoveRule();

  @override
  PieceType get pieceType => PieceType.cannon;

  @override
  List<BoardPosition> getPseudoLegalTargets(
    XiangqiBoard board,
    BoardPiece piece,
  ) {
    final targets = <BoardPosition>[];
    for (final direction in straightDirections) {
      var row = piece.row + direction[0];
      var col = piece.col + direction[1];
      var hasScreen = false;
      while (XiangqiBoard.isWithinBounds(row, col)) {
        final occupant = board.pieceAt(row, col);
        if (!hasScreen) {
          if (occupant == null) {
            targets.add(BoardPosition(row, col));
          } else {
            hasScreen = true;
          }
        } else if (occupant != null) {
          if (occupant.side != piece.side) {
            targets.add(BoardPosition(row, col));
          }
          break;
        }
        row += direction[0];
        col += direction[1];
      }
    }
    return targets;
  }

  @override
  bool canAttackSquare(
    XiangqiBoard board,
    BoardPiece piece,
    BoardPosition target,
  ) {
    return countPiecesBetween(board, piece.position, target) == 1;
  }
}
