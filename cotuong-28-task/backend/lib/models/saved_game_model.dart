import 'chess_models.dart';

enum SavedGameStatus {
  /// Saved with the consent of both players; it can be continued.
  paused,

  /// Has a result; it can only be replayed.
  finished;

  static SavedGameStatus fromValue(String value) {
    return SavedGameStatus.values.firstWhere(
      (item) => item.name == value,
      orElse: () =>
          throw ArgumentError.value(value, 'value', 'Invalid SavedGameStatus'),
    );
  }
}

/// One stored game per match, so saving again overwrites it (MC-84).
class SavedGameModel {
  final String matchId;
  final String roomId;
  final String redPlayerId;
  final String blackPlayerId;
  final SavedGameStatus status;
  final List<BoardPiece> pieces;
  final ChessSide activeTurn;
  final int moveCount;
  final int redRemainingMs;
  final int blackRemainingMs;
  final int initialTimeMs;
  final int incrementMs;
  final List<String> positions;
  final String? winnerSide;
  final String? endReason;
  final DateTime savedAt;

  /// Players who removed this game from their own list.
  final List<String> hiddenFor;

  const SavedGameModel({
    required this.matchId,
    required this.roomId,
    required this.redPlayerId,
    required this.blackPlayerId,
    required this.status,
    required this.pieces,
    required this.activeTurn,
    required this.moveCount,
    required this.redRemainingMs,
    required this.blackRemainingMs,
    required this.initialTimeMs,
    required this.incrementMs,
    required this.savedAt,
    this.positions = const [],
    this.winnerSide,
    this.endReason,
    this.hiddenFor = const [],
  });

  bool hasPlayer(String userId) =>
      userId == redPlayerId || userId == blackPlayerId;

  bool isVisibleTo(String userId) =>
      hasPlayer(userId) && !hiddenFor.contains(userId);

  SavedGameModel hideFor(String userId) {
    return SavedGameModel(
      matchId: matchId,
      roomId: roomId,
      redPlayerId: redPlayerId,
      blackPlayerId: blackPlayerId,
      status: status,
      pieces: pieces,
      activeTurn: activeTurn,
      moveCount: moveCount,
      redRemainingMs: redRemainingMs,
      blackRemainingMs: blackRemainingMs,
      initialTimeMs: initialTimeMs,
      incrementMs: incrementMs,
      savedAt: savedAt,
      positions: positions,
      winnerSide: winnerSide,
      endReason: endReason,
      hiddenFor: [...hiddenFor.where((id) => id != userId), userId],
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': matchId,
      'matchId': matchId,
      'roomId': roomId,
      'redPlayerId': redPlayerId,
      'blackPlayerId': blackPlayerId,
      'status': status.name,
      'activeTurn': activeTurn.value,
      'moveCount': moveCount,
      'clocks': {
        'redRemainingMs': redRemainingMs,
        'blackRemainingMs': blackRemainingMs,
        'initialTimeMs': initialTimeMs,
        'incrementMs': incrementMs,
      },
      'winnerSide': winnerSide,
      'endReason': endReason,
      'savedAt': savedAt.toUtc().toIso8601String(),
    };
  }
}
