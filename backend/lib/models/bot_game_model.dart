import '../engine/bot_engine.dart';
import '../engine/xiangqi_board.dart';
import 'chess_models.dart';

enum BotGameStatus {
  active,
  paused,
  finished;

  static BotGameStatus fromValue(String value) {
    return BotGameStatus.values.firstWhere(
      (item) => item.name == value,
      orElse: () =>
          throw ArgumentError.value(value, 'value', 'Invalid BotGameStatus'),
    );
  }
}

/// A game against the computer. The board is rebuilt from the move list.
class BotGameModel {
  final String id;
  final String userId;
  final BotLevel level;
  final ChessSide playerColor;
  final BotGameStatus status;
  final List<ChessMove> moves;
  final int initialTimeMs;
  final int redRemainingMs;
  final int blackRemainingMs;
  final DateTime? turnStartedAt;
  final String? winnerSide;
  final String? endReason;
  final int undosUsed;
  final int hintsUsed;
  final DateTime createdAt;
  final DateTime updatedAt;

  const BotGameModel({
    required this.id,
    required this.userId,
    required this.level,
    required this.playerColor,
    required this.status,
    required this.moves,
    required this.initialTimeMs,
    required this.redRemainingMs,
    required this.blackRemainingMs,
    required this.createdAt,
    required this.updatedAt,
    this.turnStartedAt,
    this.winnerSide,
    this.endReason,
    this.undosUsed = 0,
    this.hintsUsed = 0,
  });

  bool get untimed => initialTimeMs <= 0;

  bool get assisted => undosUsed > 0 || hintsUsed > 0;

  ChessSide get activeTurn =>
      moves.length.isEven ? ChessSide.red : ChessSide.black;

  XiangqiBoard get board => moves.fold(
        XiangqiBoard.initial(),
        (board, move) => board.applyMove(move),
      );

  /// Every position reached so far, for the repetition draw.
  List<String> get positions {
    var current = XiangqiBoard.initial();
    var turn = ChessSide.red;
    final keys = [current.positionKey(turn)];
    for (final move in moves) {
      current = current.applyMove(move);
      turn = turn.opposite;
      keys.add(current.positionKey(turn));
    }
    return keys;
  }

  int remainingMs(ChessSide side) =>
      side == ChessSide.red ? redRemainingMs : blackRemainingMs;

  BotGameModel copyWith({
    BotGameStatus? status,
    List<ChessMove>? moves,
    int? redRemainingMs,
    int? blackRemainingMs,
    DateTime? turnStartedAt,
    bool clearTurnStartedAt = false,
    String? winnerSide,
    String? endReason,
    int? undosUsed,
    int? hintsUsed,
    DateTime? updatedAt,
  }) {
    return BotGameModel(
      id: id,
      userId: userId,
      level: level,
      playerColor: playerColor,
      status: status ?? this.status,
      moves: moves ?? this.moves,
      initialTimeMs: initialTimeMs,
      redRemainingMs: redRemainingMs ?? this.redRemainingMs,
      blackRemainingMs: blackRemainingMs ?? this.blackRemainingMs,
      turnStartedAt:
          clearTurnStartedAt ? null : (turnStartedAt ?? this.turnStartedAt),
      winnerSide: winnerSide ?? this.winnerSide,
      endReason: endReason ?? this.endReason,
      undosUsed: undosUsed ?? this.undosUsed,
      hintsUsed: hintsUsed ?? this.hintsUsed,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
