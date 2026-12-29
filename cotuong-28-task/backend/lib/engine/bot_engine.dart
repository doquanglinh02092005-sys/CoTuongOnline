import 'dart:isolate';
import 'dart:math';

import '../models/chess_models.dart';
import 'check_evaluator.dart';
import 'piece_rule_registry.dart';
import 'xiangqi_board.dart';

enum BotLevel {
  easy,
  medium,
  hard;

  static BotLevel fromValue(String value) {
    return BotLevel.values.firstWhere(
      (item) => item.name == value,
      orElse: () =>
          throw ArgumentError.value(value, 'value', 'Invalid BotLevel'),
    );
  }
}

/// Chooses moves for the computer player: alpha-beta search that deepens until
/// the level's depth or the time budget is reached.
class BotEngine {
  static const int _mateScore = 1000000;

  final PieceRuleRegistry registry;
  final CheckEvaluator checkEvaluator;
  final Random _random;

  BotEngine({PieceRuleRegistry? registry, Random? random})
      : this._(registry ?? PieceRuleRegistry.assignedDefaults(), random);

  BotEngine._(this.registry, Random? random)
      : checkEvaluator = CheckEvaluator(registry),
        _random = random ?? Random();

  static int depthFor(BotLevel level) {
    return switch (level) {
      BotLevel.easy => 1,
      BotLevel.medium => 3,
      BotLevel.hard => 5,
    };
  }

  /// Legal moves of [side], captures of the most valuable pieces first.
  List<ChessMove> legalMoves(XiangqiBoard board, ChessSide side) {
    final scored = <(int, ChessMove)>[];
    for (final piece in board.piecesOf(side)) {
      final rule = registry.ruleFor(piece.type);
      if (rule == null) {
        continue;
      }
      for (final target in rule.getPseudoLegalTargets(board, piece)) {
        final victim = board.pieceAt(target.row, target.col);
        if (victim != null && victim.side == side) {
          continue;
        }
        final move = ChessMove(
          fromRow: piece.row,
          fromCol: piece.col,
          toRow: target.row,
          toCol: target.col,
        );
        final next = board.applyMove(move);
        if (checkEvaluator.hasFlyingGeneralViolation(next) ||
            checkEvaluator.isInCheck(next, side)) {
          continue;
        }
        final score = victim == null
            ? 0
            : _value(victim) * 10 - _value(piece) ~/ 10;
        scored.add((score, move));
      }
    }
    scored.sort((a, b) => b.$1.compareTo(a.$1));
    return [for (final entry in scored) entry.$2];
  }

  /// Returns null when [side] has no legal move.
  ChessMove? chooseMove(
    XiangqiBoard board,
    ChessSide side,
    BotLevel level, {
    Duration budget = const Duration(seconds: 5),
  }) {
    final moves = legalMoves(board, side);
    if (moves.isEmpty) {
      return null;
    }
    if (level == BotLevel.easy) {
      return _chooseEasy(board, side, moves);
    }

    final watch = Stopwatch()..start();
    var best = moves.first;
    for (var depth = 1; depth <= depthFor(level); depth++) {
      var alpha = -_mateScore * 2;
      ChessMove? bestAtDepth;
      var complete = true;
      for (final move in moves) {
        if (watch.elapsed >= budget) {
          complete = false;
          break;
        }
        final score = -_search(
          board.applyMove(move),
          side.opposite,
          depth - 1,
          -_mateScore * 2,
          -alpha,
          watch,
          budget,
        );
        if (score > alpha) {
          alpha = score;
          bestAtDepth = move;
        }
      }
      // An unfinished depth is ignored: its last scores are cut short.
      if (complete && bestAtDepth != null) {
        best = bestAtDepth;
        // Search the best move first at the next depth.
        moves
          ..remove(best)
          ..insert(0, best);
      }
      if (!complete) {
        break;
      }
    }
    return best;
  }

  /// Looks one move ahead and picks loosely, so beginners can win.
  ChessMove _chooseEasy(
    XiangqiBoard board,
    ChessSide side,
    List<ChessMove> moves,
  ) {
    if (_random.nextInt(100) < 35) {
      return moves[_random.nextInt(moves.length)];
    }
    var best = -_mateScore * 2;
    final choices = <ChessMove>[];
    for (final move in moves) {
      final score = _evaluate(board.applyMove(move), side);
      if (score > best) {
        best = score;
        choices.clear();
      }
      if (score == best) {
        choices.add(move);
      }
    }
    return choices[_random.nextInt(choices.length)];
  }

  int _search(
    XiangqiBoard board,
    ChessSide side,
    int depth,
    int alpha,
    int beta,
    Stopwatch watch,
    Duration budget,
  ) {
    if (depth == 0 || watch.elapsed >= budget) {
      return _evaluate(board, side);
    }
    final moves = legalMoves(board, side);
    if (moves.isEmpty) {
      // No move loses; a quicker win scores higher.
      return -_mateScore - depth;
    }
    var best = alpha;
    for (final move in moves) {
      final score = -_search(
        board.applyMove(move),
        side.opposite,
        depth - 1,
        -beta,
        -best,
        watch,
        budget,
      );
      if (score >= beta) {
        return score;
      }
      if (score > best) {
        best = score;
      }
    }
    return best;
  }

  /// Material and position from the point of view of [side].
  int _evaluate(XiangqiBoard board, ChessSide side) {
    var score = 0;
    for (final piece in board.pieces) {
      var value = _value(piece);
      final advanced =
          piece.side == ChessSide.red ? 9 - piece.row : piece.row;
      if (piece.type == PieceType.soldier && advanced >= 5) {
        value += 100;
      }
      if (piece.type == PieceType.horse ||
          piece.type == PieceType.cannon ||
          piece.type == PieceType.chariot ||
          piece.type == PieceType.soldier) {
        value += (4 - (piece.col - 4).abs()) * 4 + min(advanced, 7) * 3;
      }
      score += piece.side == side ? value : -value;
    }
    return score;
  }

  static int _value(BoardPiece piece) {
    return switch (piece.type) {
      PieceType.general => 10000,
      PieceType.chariot => 900,
      PieceType.cannon => 450,
      PieceType.horse => 400,
      PieceType.elephant => 200,
      PieceType.advisor => 200,
      PieceType.soldier => 100,
    };
  }
}

/// Runs the search in another isolate so the server keeps answering.
Future<ChessMove?> searchBotMove(
  List<BoardPiece> pieces,
  ChessSide side,
  BotLevel level,
  Duration budget,
) {
  return Isolate.run(
    () => BotEngine().chooseMove(
      XiangqiBoard.fromPieces(pieces),
      side,
      level,
      budget: budget,
    ),
  );
}
