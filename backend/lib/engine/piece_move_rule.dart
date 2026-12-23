import '../models/chess_models.dart';
import 'xiangqi_board.dart';

abstract interface class PieceMoveRule {
  PieceType get pieceType;

  List<BoardPosition> getPseudoLegalTargets(
    XiangqiBoard board,
    BoardPiece piece,
  );

  bool canAttackSquare(
    XiangqiBoard board,
    BoardPiece piece,
    BoardPosition target,
  );
}
