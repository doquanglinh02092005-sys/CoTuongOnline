import '../models/chess_models.dart';
import 'piece_move_rule.dart';
import 'xiangqi_board.dart';

/// MC-23: Mã đi chữ L và bị cản chân.
class HorseMoveRule implements PieceMoveRule {
  static const List<List<int>> _offsets = [
    [-2, -1],
    [-2, 1],
    [2, -1],
    [2, 1],
    [-1, -2],
    [1, -2],
    [-1, 2],
    [1, 2],
  ];

  const HorseMoveRule();

  @override
  PieceType get pieceType => PieceType.horse;

  /// Chân Mã là giao điểm kề Mã theo hướng đi 2 giao điểm.
  static bool _isLegBlocked(
    XiangqiBoard board,
    BoardPiece piece,
    int rowOffset,
    int colOffset,
  ) {
    final legRow = piece.row + (rowOffset.abs() == 2 ? rowOffset.sign : 0);
    final legCol = piece.col + (colOffset.abs() == 2 ? colOffset.sign : 0);
    return board.pieceAt(legRow, legCol) != null;
  }

  @override
  List<BoardPosition> getPseudoLegalTargets(
    XiangqiBoard board,
    BoardPiece piece,
  ) {
    final targets = <BoardPosition>[];
    for (final offset in _offsets) {
      final row = piece.row + offset[0];
      final col = piece.col + offset[1];
      if (!XiangqiBoard.isWithinBounds(row, col) ||
          _isLegBlocked(board, piece, offset[0], offset[1])) {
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
    final rowOffset = target.row - piece.row;
    final colOffset = target.col - piece.col;
    final isHorseShape = (rowOffset.abs() == 2 && colOffset.abs() == 1) ||
        (rowOffset.abs() == 1 && colOffset.abs() == 2);
    return isHorseShape &&
        !_isLegBlocked(board, piece, rowOffset, colOffset);
  }
}
