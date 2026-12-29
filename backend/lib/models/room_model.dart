enum RoomStatus {
  waiting,
  full,
  playing,
  finished,
  closed;

  String get value => name;

  /// Seats can still change and a match can be started.
  bool get isSetup => this == RoomStatus.waiting || this == RoomStatus.full;

  /// A user may be a member of only one open room at a time.
  bool get isOpen => isSetup || this == RoomStatus.playing;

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
  final String name;
  final bool isPrivate;

  /// Never serialized to clients.
  final String? passwordHash;
  final bool allowTextChat;
  final bool allowVideoChat;
  final DateTime? lastActivityAt;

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
    this.name = '',
    this.isPrivate = false,
    this.passwordHash,
    this.allowTextChat = true,
    this.allowVideoChat = true,
    this.lastActivityAt,
  });

  RoomModel copyWith({
    String? hostUserId,
    DateTime? lastActivityAt,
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
      hostUserId: hostUserId ?? this.hostUserId,
      status: status ?? this.status,
      timeControlSeconds: timeControlSeconds ?? this.timeControlSeconds,
      incrementSeconds: incrementSeconds ?? this.incrementSeconds,
      winnerSide: winnerSide ?? this.winnerSide,
      endReason: endReason ?? this.endReason,
      createdAt: createdAt,
      startedAt: startedAt ?? this.startedAt,
      endedAt: endedAt ?? this.endedAt,
      name: name,
      isPrivate: isPrivate,
      passwordHash: passwordHash,
      allowTextChat: allowTextChat,
      allowVideoChat: allowVideoChat,
      lastActivityAt: lastActivityAt ?? this.lastActivityAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'roomCode': roomCode,
      'name': name,
      'isPrivate': isPrivate,
      'allowTextChat': allowTextChat,
      'allowVideoChat': allowVideoChat,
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
