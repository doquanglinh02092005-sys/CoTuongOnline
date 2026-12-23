enum RoomStatus {
  waiting,
  playing,
  finished,
  closed;

  String get value => name;

  static RoomStatus fromValue(String value) {
    return RoomStatus.values.firstWhere(
      (item) => item.name == value,
      orElse: () =>
          throw ArgumentError.value(value, 'value', 'Invalid RoomStatus'),
    );
  }
}

class RoomModel {
  final String id;
  final String roomCode;
  final String hostUserId;
  final RoomStatus status;
  final int timeControlSeconds;
  final int incrementSeconds;
  final String? winnerSide;
  final String? endReason;
  final DateTime createdAt;
  final DateTime? startedAt;
  final DateTime? endedAt;

  const RoomModel({
    required this.id,
    required this.roomCode,
    required this.hostUserId,
    required this.status,
    required this.createdAt,
    this.timeControlSeconds = 600,
    this.incrementSeconds = 0,
    this.winnerSide,
    this.endReason,
    this.startedAt,
    this.endedAt,
  });

  RoomModel copyWith({
    RoomStatus? status,
    int? timeControlSeconds,
    int? incrementSeconds,
    String? winnerSide,
    String? endReason,
    DateTime? startedAt,
    DateTime? endedAt,
  }) {
    return RoomModel(
      id: id,
      roomCode: roomCode,
      hostUserId: hostUserId,
      status: status ?? this.status,
      timeControlSeconds: timeControlSeconds ?? this.timeControlSeconds,
      incrementSeconds: incrementSeconds ?? this.incrementSeconds,
      winnerSide: winnerSide ?? this.winnerSide,
      endReason: endReason ?? this.endReason,
      createdAt: createdAt,
      startedAt: startedAt ?? this.startedAt,
      endedAt: endedAt ?? this.endedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'roomCode': roomCode,
      'hostUserId': hostUserId,
      'status': status.value,
      'timeControlSeconds': timeControlSeconds,
      'incrementSeconds': incrementSeconds,
      'winnerSide': winnerSide,
      'endReason': endReason,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'startedAt': startedAt?.toUtc().toIso8601String(),
      'endedAt': endedAt?.toUtc().toIso8601String(),
    };
  }
}
