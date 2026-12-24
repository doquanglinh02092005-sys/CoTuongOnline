enum MatchResult {
  redWin('red_win'),
  blackWin('black_win'),
  draw('draw'),
  ongoing('ongoing');

  final String value;

  const MatchResult(this.value);

  static MatchResult fromValue(String value) {
    return MatchResult.values.firstWhere(
      (item) => item.value == value,
      orElse: () =>
          throw ArgumentError.value(value, 'value', 'Invalid MatchResult'),
    );
  }
}

enum MatchEndReason {
  checkmate('checkmate'),
  timeout('timeout'),
  disconnectForfeit('disconnect_forfeit'),
  resign('resign');

  final String value;

  const MatchEndReason(this.value);

  static MatchEndReason fromValue(String value) {
    return MatchEndReason.values.firstWhere(
      (item) => item.value == value,
      orElse: () =>
          throw ArgumentError.value(value, 'value', 'Invalid MatchEndReason'),
    );
  }
}

class MatchHistoryModel {
  final String id;
  final String roomId;
  final String redPlayerId;
  final String blackPlayerId;
  final int initialTimeMs;
  final MatchResult result;
  final MatchEndReason? endReason;
  final DateTime startedAt;
  final DateTime? endedAt;

  const MatchHistoryModel({
    required this.id,
    required this.roomId,
    required this.redPlayerId,
    required this.blackPlayerId,
    required this.initialTimeMs,
    required this.result,
    required this.startedAt,
    this.endReason,
    this.endedAt,
  });

  MatchHistoryModel copyWith({
    MatchResult? result,
    MatchEndReason? endReason,
    DateTime? endedAt,
  }) {
    return MatchHistoryModel(
      id: id,
      roomId: roomId,
      redPlayerId: redPlayerId,
      blackPlayerId: blackPlayerId,
      initialTimeMs: initialTimeMs,
      result: result ?? this.result,
      endReason: endReason ?? this.endReason,
      startedAt: startedAt,
      endedAt: endedAt ?? this.endedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'roomId': roomId,
      'redPlayerId': redPlayerId,
      'blackPlayerId': blackPlayerId,
      'initialTimeMs': initialTimeMs,
      'result': result.value,
      'endReason': endReason?.value,
      'startedAt': startedAt.toUtc().toIso8601String(),
      'endedAt': endedAt?.toUtc().toIso8601String(),
    };
  }
}
