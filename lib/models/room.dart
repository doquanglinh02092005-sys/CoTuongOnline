class RoomMember {
  final String username;
  final bool isHost;
  final bool isReady;
  final bool isOnline;

  const RoomMember({
    required this.username,
    required this.isHost,
    required this.isReady,
    required this.isOnline,
  });

  factory RoomMember.fromJson(Map<String, dynamic> json) => RoomMember(
    username: json['username'] as String,
    isHost: json['isHost'] as bool? ?? false,
    isReady: json['isReady'] as bool? ?? false,
    isOnline: json['isOnline'] as bool? ?? true,
  );

  Map<String, dynamic> toJson() => {
    'username': username,
    'isHost': isHost,
    'isReady': isReady,
    'isOnline': isOnline,
  };
}

class Room {
  final String code;
  final int minutes;
  final List<RoomMember> members;

  const Room({
    required this.code,
    required this.minutes,
    required this.members,
  });

  factory Room.fromJson(Map<String, dynamic> json) => Room(
    code: json['code'] as String,
    minutes: (json['minutes'] as num).toInt(),
    members: [
      for (final m in json['members'] as List)
        RoomMember.fromJson(Map<String, dynamic>.from(m as Map)),
    ],
  );

  Map<String, dynamic> toJson() => {
    'code': code,
    'minutes': minutes,
    'members': [for (final m in members) m.toJson()],
  };

  bool get isFull => members.length >= 2;

  bool get allReady => isFull && members.every((m) => m.isHost || m.isReady);

  RoomMember? member(String username) {
    for (final m in members) {
      if (m.username == username) return m;
    }
    return null;
  }

  RoomMember? opponentOf(String username) {
    for (final m in members) {
      if (m.username != username) return m;
    }
    return null;
  }
}

class RoomInvite {
  final String id;
  final String from;
  final String roomCode;
  final int minutes;

  const RoomInvite({
    required this.id,
    required this.from,
    required this.roomCode,
    required this.minutes,
  });

  factory RoomInvite.fromJson(Map<String, dynamic> json) => RoomInvite(
    id: json['id'] as String,
    from: json['from'] as String,
    roomCode: json['roomCode'] as String,
    minutes: (json['minutes'] as num).toInt(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'from': from,
    'roomCode': roomCode,
    'minutes': minutes,
  };
}
