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

/// Các lựa chọn khi tạo phòng.
class RoomOptions {
  final String name;
  final bool isPrivate;
  final String password;

  /// Màu quân của chủ phòng ở ván đầu: red, black hoặc random.
  final String hostColor;

  /// Số phút mỗi bên, 0 là không giới hạn.
  final int minutes;
  final bool allowTextChat;
  final bool allowVideoChat;

  const RoomOptions({
    this.name = 'Phòng cờ tướng',
    this.isPrivate = false,
    this.password = '',
    this.hostColor = 'red',
    this.minutes = 10,
    this.allowTextChat = true,
    this.allowVideoChat = true,
  });

  factory RoomOptions.fromJson(Map<String, dynamic> json) => RoomOptions(
    name: json['name'] as String? ?? 'Phòng cờ tướng',
    isPrivate: json['isPrivate'] as bool? ?? false,
    password: json['password'] as String? ?? '',
    hostColor: json['hostColor'] as String? ?? 'red',
    minutes: (json['minutes'] as num? ?? 0).toInt(),
    allowTextChat: json['allowTextChat'] as bool? ?? true,
    allowVideoChat: json['allowVideoChat'] as bool? ?? true,
  );

  /// Mật khẩu chỉ gửi lên lúc tạo phòng, không gửi cho người trong phòng.
  Map<String, dynamic> toJson({bool withPassword = false}) => {
    'name': name,
    'isPrivate': isPrivate,
    if (withPassword) 'password': password,
    'hostColor': hostColor,
    'minutes': minutes,
    'allowTextChat': allowTextChat,
    'allowVideoChat': allowVideoChat,
  };

  String get colorText => switch (hostColor) {
    'red' => 'Chủ phòng cầm quân đỏ',
    'black' => 'Chủ phòng cầm quân đen',
    _ => 'Màu quân ngẫu nhiên',
  };

  bool sameAs(RoomOptions other) => '${toJson()}' == '${other.toJson()}';
}

String minutesText(int minutes) =>
    minutes == 0 ? 'Không giới hạn' : '$minutes phút mỗi bên';

/// Một dòng trong danh sách phòng ở sảnh.
class RoomSummary {
  final String code;
  final String name;
  final String host;
  final int minutes;
  final bool isPrivate;
  final int members;
  final bool playing;

  const RoomSummary({
    required this.code,
    required this.name,
    required this.host,
    required this.minutes,
    required this.isPrivate,
    required this.members,
    required this.playing,
  });

  factory RoomSummary.fromJson(Map<String, dynamic> json) => RoomSummary(
    code: json['code'] as String,
    name: json['name'] as String,
    host: json['host'] as String,
    minutes: (json['minutes'] as num).toInt(),
    isPrivate: json['isPrivate'] as bool? ?? false,
    members: (json['members'] as num).toInt(),
    playing: json['playing'] as bool? ?? false,
  );

  Map<String, dynamic> toJson() => {
    'code': code,
    'name': name,
    'host': host,
    'minutes': minutes,
    'isPrivate': isPrivate,
    'members': members,
    'playing': playing,
  };
}

class Room {
  final String code;
  final RoomOptions options;
  final List<RoomMember> members;

  const Room({
    required this.code,
    required this.options,
    required this.members,
  });

  factory Room.fromJson(Map<String, dynamic> json) => Room(
    code: json['code'] as String,
    options: RoomOptions.fromJson(json),
    members: [
      for (final m in json['members'] as List)
        RoomMember.fromJson(Map<String, dynamic>.from(m as Map)),
    ],
  );

  Map<String, dynamic> toJson() => {
    ...options.toJson(),
    'code': code,
    'members': [for (final m in members) m.toJson()],
  };

  bool get isFull => members.length >= 2;

  int get minutes => options.minutes;

  bool get allReady => isFull && members.every((m) => m.isReady);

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
  final String roomName;
  final int minutes;

  /// Còn bao nhiêu giây để trả lời, tính từ lúc nhận.
  final int secondsLeft;

  const RoomInvite({
    required this.id,
    required this.from,
    required this.roomCode,
    required this.roomName,
    required this.minutes,
    this.secondsLeft = 60,
  });

  factory RoomInvite.fromJson(Map<String, dynamic> json) => RoomInvite(
    id: json['id'] as String,
    from: json['from'] as String,
    roomCode: json['roomCode'] as String,
    roomName: json['roomName'] as String? ?? '',
    secondsLeft: (json['secondsLeft'] as num? ?? 60).toInt(),
    minutes: (json['minutes'] as num).toInt(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'from': from,
    'roomCode': roomCode,
    'roomName': roomName,
    'secondsLeft': secondsLeft,
    'minutes': minutes,
  };
}
