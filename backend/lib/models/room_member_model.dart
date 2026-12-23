enum RoomMemberRole {
  red,
  black,
  spectator;

  String get value => name;

  bool get isPlayer =>
      this == RoomMemberRole.red || this == RoomMemberRole.black;

  static RoomMemberRole fromValue(String value) {
    return RoomMemberRole.values.firstWhere(
      (item) => item.name == value,
      orElse: () =>
          throw ArgumentError.value(value, 'value', 'Invalid RoomMemberRole'),
    );
  }
}

enum ConnectionStatus {
  connected,
  disconnected;

  String get value => name;

  static ConnectionStatus fromValue(String value) {
    return ConnectionStatus.values.firstWhere(
      (item) => item.name == value,
      orElse: () =>
          throw ArgumentError.value(value, 'value', 'Invalid ConnectionStatus'),
    );
  }
}

class RoomMemberModel {
  final String id;
  final String roomId;
  final String userId;
  final RoomMemberRole role;
  final bool isReady;
  final ConnectionStatus connectionStatus;
  final DateTime? disconnectedAt;
  final DateTime joinedAt;

  const RoomMemberModel({
    required this.id,
    required this.roomId,
    required this.userId,
    required this.role,
    required this.joinedAt,
    this.isReady = false,
    this.connectionStatus = ConnectionStatus.connected,
    this.disconnectedAt,
  });

  RoomMemberModel copyWith({
    RoomMemberRole? role,
    bool? isReady,
    ConnectionStatus? connectionStatus,
    DateTime? disconnectedAt,
    bool clearDisconnectedAt = false,
  }) {
    return RoomMemberModel(
      id: id,
      roomId: roomId,
      userId: userId,
      role: role ?? this.role,
      isReady: isReady ?? this.isReady,
      connectionStatus: connectionStatus ?? this.connectionStatus,
      disconnectedAt:
          clearDisconnectedAt ? null : (disconnectedAt ?? this.disconnectedAt),
      joinedAt: joinedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'roomId': roomId,
      'userId': userId,
      'role': role.value,
      'isReady': isReady,
      'connectionStatus': connectionStatus.value,
      'disconnectedAt': disconnectedAt?.toUtc().toIso8601String(),
      'joinedAt': joinedAt.toUtc().toIso8601String(),
    };
  }
}
