import '../models/chess_models.dart';
import 'move_validator.dart';
import 'piece_rule_registry.dart';
import 'xiangqi_board.dart';

class CheckEvaluation {
  final bool isCheck;
  final bool isCheckmate;
  final List<BoardPiece> checkingPieces;
  final ChessSide? winnerSide;

  const CheckEvaluation({
    required this.isCheck,
    required this.isCheckmate,
    required this.checkingPieces,
    this.winnerSide,
  });

  Map<String, dynamic> toJson() {
    return {
      'isCheck': isCheck,
      'isCheckmate': isCheckmate,
      'checkingPieces': checkingPieces.map((piece) => piece.toJson()).toList(),
      'winnerSide': winnerSide?.value,
    };
  }
}

class CheckEvaluator {
  final PieceRuleRegistry registry;

  const CheckEvaluator(this.registry);

  bool hasFlyingGeneralViolation(XiangqiBoard board) {
    final redGeneral = board.findGeneral(ChessSide.red);
    final blackGeneral = board.findGeneral(ChessSide.black);
    if (redGeneral == null || blackGeneral == null) {
      return false;
    }
    if (redGeneral.col != blackGeneral.col) {
      return false;
    }
    final minRow =
        redGeneral.row < blackGeneral.row ? redGeneral.row : blackGeneral.row;
    final maxRow =
        redGeneral.row > blackGeneral.row ? redGeneral.row : blackGeneral.row;
    for (var row = minRow + 1; row < maxRow; row++) {
      if (board.pieceAt(row, redGeneral.col) != null) {
        return false;
      }
    }
    return true;
  }

  List<BoardPiece> findCheckingPieces(XiangqiBoard board, ChessSide side) {
    final general = board.findGeneral(side);
    if (general == null) {
      return const [];
    }
    final attackers = <BoardPiece>[];
    final opponentSide = side.opposite;
    for (final piece in board.piecesOf(opponentSide)) {
      final rule = registry.ruleFor(piece.type);
      if (rule != null && rule.canAttackSquare(board, piece, general.position)) {
        attackers.add(piece);
      }
    }
    return attackers;
  }

  bool isInCheck(XiangqiBoard board, ChessSide side) {
    return findCheckingPieces(board, side).isNotEmpty;
  }

  bool isCheckmate(
    XiangqiBoard board,
    ChessSide side,
    MoveValidator validator,
  ) {
    final ownPieces = board.piecesOf(side);
    final inCheck = isInCheck(board, side);
    var hasUnregisteredOwnPiece = false;

    for (final piece in ownPieces) {
      if (!registry.hasRule(piece.type)) {
        hasUnregisteredOwnPiece = true;
        continue;
      }
      final legalTargets = validator.getLegalMoves(
        board,
        piece.row,
        piece.col,
        activeTurn: side,
      );
      if (legalTargets.isNotEmpty) {
        return false;
      }
    }

    if (inCheck) {
      return true;
    }
    return !hasUnregisteredOwnPiece;
  }

  CheckEvaluation evaluate(
    XiangqiBoard board,
    ChessSide defenderSide,
    MoveValidator validator,
  ) {
    final checkingPieces = findCheckingPieces(board, defenderSide);
    final inCheck = checkingPieces.isNotEmpty;
    final checkmate = isCheckmate(board, defenderSide, validator);
    return CheckEvaluation(
      isCheck: inCheck,
      isCheckmate: checkmate,
      checkingPieces: checkingPieces,
      winnerSide: checkmate ? defenderSide.opposite : null,
    );
  }
}
