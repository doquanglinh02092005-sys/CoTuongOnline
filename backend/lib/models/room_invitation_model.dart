enum InvitationStatus {
  pending,
  accepted,
  rejected,
  expired;

  String get value => name;

  static InvitationStatus fromValue(String value) {
    return InvitationStatus.values.firstWhere(
      (item) => item.name == value,
      orElse: () =>
          throw ArgumentError.value(value, 'value', 'Invalid InvitationStatus'),
    );
  }
}

class RoomInvitationModel {
  final String id;
  final String roomId;
  final String senderId;
  final String receiverId;
  final InvitationStatus status;
  final DateTime createdAt;
  final DateTime? respondedAt;

  const RoomInvitationModel({
    required this.id,
    required this.roomId,
    required this.senderId,
    required this.receiverId,
    required this.status,
    required this.createdAt,
    this.respondedAt,
  });

  RoomInvitationModel copyWith({
    InvitationStatus? status,
    DateTime? respondedAt,
  }) {
    return RoomInvitationModel(
      id: id,
      roomId: roomId,
      senderId: senderId,
      receiverId: receiverId,
      status: status ?? this.status,
      createdAt: createdAt,
      respondedAt: respondedAt ?? this.respondedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'roomId': roomId,
      'senderId': senderId,
      'receiverId': receiverId,
      'status': status.value,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'respondedAt': respondedAt?.toUtc().toIso8601String(),
    };
  }
}
