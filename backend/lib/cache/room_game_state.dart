import '../engine/xiangqi_board.dart';
import '../models/chess_models.dart';

class PlayerConnectionInfo {
  final String userId;
  final ChessSide side;
  final bool isConnected;
  final DateTime? disconnectedAt;

  const PlayerConnectionInfo({
    required this.userId,
    required this.side,
    this.isConnected = true,
    this.disconnectedAt,
  });

  PlayerConnectionInfo copyWith({
    bool? isConnected,
    DateTime? disconnectedAt,
    bool clearDisconnectedAt = false,
  }) {
    return PlayerConnectionInfo(
      userId: userId,
      side: side,
      isConnected: isConnected ?? this.isConnected,
      disconnectedAt:
          clearDisconnectedAt ? null : (disconnectedAt ?? this.disconnectedAt),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'userId': userId,
      'side': side.value,
      'connectionStatus': isConnected ? 'connected' : 'disconnected',
      'disconnectedAt': disconnectedAt?.toUtc().toIso8601String(),
    };
  }
}

class RoomGameState {
  final String roomId;
  final String? matchId;
  final XiangqiBoard board;
  final ChessSide activeTurn;
  final int moveCount;
  final int redRemainingMs;
  final int blackRemainingMs;
  final int incrementMs;
  final DateTime? lastTurnStartedAt;
  final String status;
  final String? winnerSide;
  final String? endReason;
  final Map<ChessSide, PlayerConnectionInfo> players;
  final DateTime updatedAt;

  /// Unlimited thinking time: the clocks never run down.
  final bool untimed;

  /// Keys of every position reached so far, used for the repetition draw.
  final List<String> positions;

  const RoomGameState({
    required this.roomId,
    required this.board,
    required this.activeTurn,
    required this.moveCount,
    required this.redRemainingMs,
    required this.blackRemainingMs,
    required this.incrementMs,
    required this.status,
    required this.players,
    required this.updatedAt,
    this.matchId,
    this.lastTurnStartedAt,
    this.winnerSide,
    this.endReason,
    this.untimed = false,
    this.positions = const [],
  });

  factory RoomGameState.initial({
    required String roomId,
    required int initialTimeMs,
    int incrementMs = 0,
    String status = 'waiting',
    String? matchId,
    Map<ChessSide, PlayerConnectionInfo>? players,
    DateTime? now,
  }) {
    final timestamp = (now ?? DateTime.now()).toUtc();
    final board = XiangqiBoard.initial();
    return RoomGameState(
      roomId: roomId,
      matchId: matchId,
      board: board,
      positions: [board.positionKey(ChessSide.red)],
      activeTurn: ChessSide.red,
      moveCount: 0,
      redRemainingMs: initialTimeMs,
      blackRemainingMs: initialTimeMs,
      untimed: initialTimeMs <= 0,
      incrementMs: incrementMs,
      lastTurnStartedAt: status == 'playing' ? timestamp : null,
      status: status,
      players: Map<ChessSide, PlayerConnectionInfo>.unmodifiable(
        players ?? const {},
      ),
      updatedAt: timestamp,
    );
  }

  RoomGameState copyWith({
    String? matchId,
    XiangqiBoard? board,
    ChessSide? activeTurn,
    int? moveCount,
    int? redRemainingMs,
    int? blackRemainingMs,
    int? incrementMs,
    DateTime? lastTurnStartedAt,
    bool clearLastTurnStartedAt = false,
    String? status,
    String? winnerSide,
    String? endReason,
    Map<ChessSide, PlayerConnectionInfo>? players,
    DateTime? updatedAt,
    List<String>? positions,
  }) {
    return RoomGameState(
      roomId: roomId,
      matchId: matchId ?? this.matchId,
      board: board ?? this.board,
      activeTurn: activeTurn ?? this.activeTurn,
      moveCount: moveCount ?? this.moveCount,
      redRemainingMs: redRemainingMs ?? this.redRemainingMs,
      blackRemainingMs: blackRemainingMs ?? this.blackRemainingMs,
      incrementMs: incrementMs ?? this.incrementMs,
      lastTurnStartedAt: clearLastTurnStartedAt
          ? null
          : (lastTurnStartedAt ?? this.lastTurnStartedAt),
      status: status ?? this.status,
      winnerSide: winnerSide ?? this.winnerSide,
      endReason: endReason ?? this.endReason,
      players: players != null
          ? Map<ChessSide, PlayerConnectionInfo>.unmodifiable(players)
          : this.players,
      updatedAt: (updatedAt ?? DateTime.now()).toUtc(),
      untimed: untimed,
      positions: positions ?? this.positions,
    );
  }

  int currentRemainingMs(ChessSide side, DateTime now) {
    final base = side == ChessSide.red ? redRemainingMs : blackRemainingMs;
    if (untimed ||
        status != 'playing' ||
        activeTurn != side ||
        lastTurnStartedAt == null) {
      return base;
    }
    final elapsed = now.toUtc().difference(lastTurnStartedAt!).inMilliseconds;
    final adjusted = base - (elapsed > 0 ? elapsed : 0);
    return adjusted < 0 ? 0 : adjusted;
  }

  ChessSide? sideForUser(String userId) {
    for (final entry in players.entries) {
      if (entry.value.userId == userId) {
        return entry.key;
      }
    }
    return null;
  }

  Map<String, dynamic> toSnapshotJson({DateTime? now}) {
    final refTime = (now ?? DateTime.now()).toUtc();
    return {
      'roomId': roomId,
      'matchId': matchId,
      'status': status,
      'activeTurn': activeTurn.value,
      'moveCount': moveCount,
      'untimed': untimed,
      'clocks': {
        'redRemainingMs': currentRemainingMs(ChessSide.red, refTime),
        'blackRemainingMs': currentRemainingMs(ChessSide.black, refTime),
        'incrementMs': incrementMs,
      },
      'winnerSide': winnerSide,
      'endReason': endReason,
      'players': {
        for (final entry in players.entries)
          entry.key.value: entry.value.toJson(),
      },
      'board': board.toSnapshotJson(),
      'updatedAt': updatedAt.toIso8601String(),
    };
  }
}
