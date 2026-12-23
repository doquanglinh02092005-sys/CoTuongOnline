import '../models/chess_models.dart';
import 'check_evaluator.dart';
import 'piece_rule_registry.dart';
import 'xiangqi_board.dart';

class MoveValidationResult {
  final bool isValid;
  final String? reasonCode;
  final String? message;
  final BoardPiece? movedPiece;
  final BoardPiece? capturedPiece;
  final XiangqiBoard? nextBoard;

  const MoveValidationResult._({
    required this.isValid,
    this.reasonCode,
    this.message,
    this.movedPiece,
    this.capturedPiece,
    this.nextBoard,
  });

  factory MoveValidationResult.valid({
    required BoardPiece movedPiece,
    required BoardPiece? capturedPiece,
    required XiangqiBoard nextBoard,
  }) {
    return MoveValidationResult._(
      isValid: true,
      movedPiece: movedPiece,
      capturedPiece: capturedPiece,
      nextBoard: nextBoard,
    );
  }

  factory MoveValidationResult.invalid({
    required String reasonCode,
    required String message,
  }) {
    return MoveValidationResult._(
      isValid: false,
      reasonCode: reasonCode,
      message: message,
    );
  }
}

class MoveValidator {
  final PieceRuleRegistry registry;
  final CheckEvaluator checkEvaluator;

  MoveValidator({
    PieceRuleRegistry? registry,
    CheckEvaluator? checkEvaluator,
  })  : registry = registry ?? PieceRuleRegistry.assignedDefaults(),
        checkEvaluator = checkEvaluator ??
            CheckEvaluator(registry ?? PieceRuleRegistry.assignedDefaults());

  MoveValidationResult validateMove(
    XiangqiBoard board,
    ChessMove move, {
    required ChessSide activeTurn,
  }) {
    if (!XiangqiBoard.isWithinBounds(move.fromRow, move.fromCol) ||
        !XiangqiBoard.isWithinBounds(move.toRow, move.toCol)) {
      return MoveValidationResult.invalid(
        reasonCode: 'OUT_OF_BOUNDS',
        message: 'Move coordinates are outside the 10x9 Xiangqi board.',
      );
    }

    if (move.fromRow == move.toRow && move.fromCol == move.toCol) {
      return MoveValidationResult.invalid(
        reasonCode: 'SAME_POSITION',
        message: 'Source and destination coordinates must be different.',
      );
    }

    final sourcePiece = board.pieceAt(move.fromRow, move.fromCol);
    if (sourcePiece == null) {
      return MoveValidationResult.invalid(
        reasonCode: 'NO_PIECE_AT_SOURCE',
        message: 'No piece exists at the source position.',
      );
    }

    if (sourcePiece.side != activeTurn) {
      return MoveValidationResult.invalid(
        reasonCode: 'NOT_YOUR_TURN',
        message: 'Piece does not belong to the active turn side.',
      );
    }

    final targetPiece = board.pieceAt(move.toRow, move.toCol);
    if (targetPiece != null && targetPiece.side == sourcePiece.side) {
      return MoveValidationResult.invalid(
        reasonCode: 'CANNOT_CAPTURE_FRIENDLY',
        message: 'Cannot capture a piece of the same side.',
      );
    }

    final rule = registry.ruleFor(sourcePiece.type);
    if (rule == null) {
      return MoveValidationResult.invalid(
        reasonCode: 'PIECE_RULE_NOT_REGISTERED',
        message:
            'No move rule is registered for piece type "${sourcePiece.type.value}".',
      );
    }

    final pseudoLegalTargets = rule.getPseudoLegalTargets(board, sourcePiece);
    if (!pseudoLegalTargets.contains(move.to)) {
      return MoveValidationResult.invalid(
        reasonCode: 'ILLEGAL_PIECE_MOVE',
        message:
            'Move violates the movement rule for "${sourcePiece.type.value}".',
      );
    }

    final simulatedBoard = board.applyMove(move);

    if (checkEvaluator.hasFlyingGeneralViolation(simulatedBoard)) {
      return MoveValidationResult.invalid(
        reasonCode: 'FLYING_GENERAL',
        message: 'Move leaves both Generals facing each other directly.',
      );
    }

    if (checkEvaluator.isInCheck(simulatedBoard, activeTurn)) {
      return MoveValidationResult.invalid(
        reasonCode: 'SELF_CHECK',
        message: 'Move leaves or places your General in check.',
      );
    }

    return MoveValidationResult.valid(
      movedPiece: sourcePiece.moveTo(move.toRow, move.toCol),
      capturedPiece: targetPiece,
      nextBoard: simulatedBoard,
    );
  }

  List<BoardPosition> getLegalMoves(
    XiangqiBoard board,
    int row,
    int col, {
    ChessSide? activeTurn,
  }) {
    if (!XiangqiBoard.isWithinBounds(row, col)) {
      return const [];
    }
    final piece = board.pieceAt(row, col);
    if (piece == null) {
      return const [];
    }
    final turn = activeTurn ?? piece.side;
    if (piece.side != turn) {
      return const [];
    }
    final rule = registry.ruleFor(piece.type);
    if (rule == null) {
      return const [];
    }

    final legal = <BoardPosition>[];
    for (final target in rule.getPseudoLegalTargets(board, piece)) {
      final result = validateMove(
        board,
        ChessMove(
          fromRow: row,
          fromCol: col,
          toRow: target.row,
          toCol: target.col,
        ),
        activeTurn: turn,
      );
      if (result.isValid) {
        legal.add(target);
      }
    }
    return legal;
  }
}
