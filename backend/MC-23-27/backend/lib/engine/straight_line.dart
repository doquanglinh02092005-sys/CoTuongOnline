import '../models/chess_models.dart';
import 'xiangqi_board.dart';

/// Bốn hướng ngang và dọc, dùng chung cho Xe và Pháo.
const List<List<int>> straightDirections = [
  [-1, 0],
  [1, 0],
  [0, -1],
  [0, 1],
];

/// Số quân nằm giữa [from] và [to] trên cùng một hàng hoặc một cột.
/// Trả về null nếu hai điểm trùng nhau hoặc không thẳng hàng.
int? countPiecesBetween(
  XiangqiBoard board,
  BoardPosition from,
  BoardPosition to,
) {
  final sameRow = from.row == to.row;
  final sameCol = from.col == to.col;
  if (sameRow == sameCol) {
    return null;
  }
  final rowStep = (to.row - from.row).sign;
  final colStep = (to.col - from.col).sign;
  var row = from.row + rowStep;
  var col = from.col + colStep;
  var count = 0;
  while (row != to.row || col != to.col) {
    if (board.pieceAt(row, col) != null) {
      count++;
    }
    row += rowStep;
    col += colStep;
  }
  return count;
}
