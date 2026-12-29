import '../models/chess_models.dart';
import 'piece_move_rule.dart';
import 'straight_line.dart';
import 'xiangqi_board.dart';

/// MC-25: Xe đi ngang hoặc dọc, không nhảy qua quân.
class ChariotMoveRule implements PieceMoveRule {
  const ChariotMoveRule();

  @override
  PieceType get pieceType => PieceType.chariot;

  @override
  List<BoardPosition> getPseudoLegalTargets(
    XiangqiBoard board,
    BoardPiece piece,
  ) {
    final targets = <BoardPosition>[];
    for (final direction in straightDirections) {
      var row = piece.row + direction[0];
      var col = piece.col + direction[1];
      while (XiangqiBoard.isWithinBounds(row, col)) {
        final occupant = board.pieceAt(row, col);
        if (occupant != null) {
          if (occupant.side != piece.side) {
            targets.add(BoardPosition(row, col));
          }
          break;
        }
        targets.add(BoardPosition(row, col));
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
    return countPiecesBetween(board, piece.position, target) == 0;
  }
}
