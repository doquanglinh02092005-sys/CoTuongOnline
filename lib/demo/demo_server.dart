import 'dart:async';
import 'dart:math';

import '../game/xiangqi_rules.dart';
import '../models/app_user.dart';
import '../models/chat_message.dart';
import '../models/chess_piece.dart';
import '../models/game_snapshot.dart';
import '../models/room.dart';
import '../services/auth_api.dart';
import '../services/hub_contract.dart';

class DemoError implements Exception {
  final String message;

  const DemoError(this.message);

  @override
  String toString() => message;
}

typedef DemoSender = void Function(String event, Map<String, dynamic> data);

class _Account {
  AppUser user;
  String password;
  bool verified;

  /// Số lần nhập sai mật khẩu liên tiếp và lúc được thử lại.
  int wrongPasswords = 0;
  DateTime? lockedUntil;

  _Account(this.user, this.password, {this.verified = false});
}

/// Một lần gửi mã OTP; mã luôn là [DemoServer.demoOtp].
class _Otp {
  final DateTime sentAt;
  int attemptsLeft = 5;

  _Otp(this.sentAt);
}

class _Room {
  final String code;
  final RoomOptions options;
  final List<String> members = [];
  final Set<String> ready = {};
  final List<ChatMessage> messages = [];
  _Game? game;

  _Room(this.code, this.options);

  int get minutes => options.minutes;
}

class _Game {
  final String id;
  final String red;
  final String black;
  final int minutes;
  final List<Move> moves = [];
  List<ChessPiece> pieces = ChessPiece.initialPieces();
  int redMs;
  int blackMs;
  DateTime turnStarted = DateTime.now();
  Timer? flag;
  String? result;
  String? reason;
  String? drawOfferFrom;
  DateTime drawOfferUntil = DateTime.now();
  Timer? drawTimer;

  /// Số nước mỗi người đã đi vào lần đề nghị hòa gần nhất của họ.
  final movesAtOffer = <String, int>{};

  int movesOf(String username) =>
      username == red ? (moves.length + 1) ~/ 2 : moves.length ~/ 2;

  int drawWait(String username) {
    final last = movesAtOffer[username];
    return last == null ? 0 : max(0, 5 - (movesOf(username) - last));
  }

  _Game(this.id, this.red, this.black, this.minutes)
    : redMs = minutes * 60000,
      blackMs = minutes * 60000;

  bool get redTurn => moves.length.isEven;
}

/// Máy chủ giả giữ dữ liệu trong bộ nhớ, để chạy và kiểm thử giao diện khi
/// chưa có Backend. KHÔNG dùng cho bản chính thức.
class DemoServer {
  static const demoOtp = '123456';

  static const loginLock = Duration(minutes: 15);

  final Duration accessTokenLife;

  /// Thời gian chờ người mất kết nối quay lại.
  final Duration leaveGrace;
  final Duration inviteLife;
  final Duration drawLife;
  final _random = Random();
  final DateTime Function() _clock;
  final _accounts = <String, _Account>{};

  /// Mã đang chờ nhập, theo mục đích và email.
  final _otps = <(bool reset, String email), _Otp>{};
  final _senders = <String, DemoSender>{};
  final _rooms = <String, _Room>{};
  final _invites = <String, (RoomInvite, String)>{};
  final _inviteTimers = <String, Timer>{};
  final _leaveTimers = <String, Timer>{};
  final _leaveAt = <String, DateTime>{};
  var _nextId = 0;

  DemoServer({
    this.accessTokenLife = const Duration(minutes: 5),
    this.leaveGrace = const Duration(seconds: 60),
    this.inviteLife = const Duration(seconds: 60),
    this.drawLife = const Duration(seconds: 30),
    this._clock = DateTime.now,
  }) {
    for (final (username, name) in [('linh', 'Linh'), ('banbe', 'Bạn Bè')]) {
      _accounts[username] = _Account(
        AppUser(
          username: username,
          fullName: name,
          email: '$username@example.com',
        ),
        '123456',
        verified: true,
      );
    }
  }

  String _id(String prefix) =>
      '$prefix${_nextId++}-${_random.nextInt(1 << 30)}';

  // ---------------------------------------------------------------- Tài khoản

  void register(RegisterData data) {
    final fields = <String, String>{};
    final existing = _accounts[data.username];
    if (existing != null && existing.verified) {
      fields['username'] = 'Tên tài khoản đã tồn tại';
    }
    if (_accounts.values.any((a) => a.verified && a.user.email == data.email)) {
      fields['email'] = 'Email đã được đăng ký';
    }
    if (fields.isNotEmpty) {
      throw ApiException(400, 'Thông tin đăng ký chưa hợp lệ.', fields);
    }
    _accounts[data.username] = _Account(
      AppUser(
        username: data.username,
        fullName: data.fullName,
        email: data.email,
        phone: data.phone,
        birthDate: data.birthDate,
        gender: data.gender,
        avatar: data.avatar,
      ),
      data.password,
    );
    _otps[(false, data.email)] = _Otp(_clock());
  }

  _Account _accountOf(String email) =>
      _accounts.values.where((a) => a.user.email == email).firstOrNull ??
      (throw const ApiException(
        404,
        'Email chưa đăng ký.',
        {},
        'ACCOUNT_NOT_FOUND',
      ));

  /// Gửi mã kích hoạt, hoặc mã đặt lại mật khẩu nếu [reset]; cách nhau 60 giây.
  void sendOtp(String email, {bool reset = false}) {
    if (_accountOf(email).verified && !reset) {
      throw const ApiException(
        409,
        'Tài khoản đã được kích hoạt. Bạn có thể đăng nhập.',
        {},
        'ALREADY_ACTIVATED',
      );
    }
    final now = _clock();
    final last = _otps[(reset, email)];
    final wait = last == null ? 0 : 60 - now.difference(last.sentAt).inSeconds;
    if (wait > 0) {
      throw ApiException(
        429,
        'Vui lòng đợi $wait giây rồi gửi lại.',
        const {},
        'OTP_RESEND_TOO_SOON',
        {'retryAfterSeconds': wait},
      );
    }
    _otps[(reset, email)] = _Otp(now);
  }

  /// Mã sống 5 phút và nhập sai tối đa 5 lần, giống Backend.
  void _checkOtp(String email, String code, {required bool reset}) {
    final otp = _otps[(reset, email)];
    if (otp == null) {
      throw const ApiException(
        400,
        'Chưa có mã xác thực. Vui lòng bấm Gửi lại mã.',
      );
    }
    if (_clock().difference(otp.sentAt) >= const Duration(minutes: 5)) {
      throw const ApiException(
        400,
        'Mã đã hết hạn. Vui lòng bấm Gửi lại mã.',
        {},
        'OTP_EXPIRED',
      );
    }
    if (otp.attemptsLeft > 0 && code == demoOtp) {
      _otps.remove((reset, email));
      return;
    }
    if (otp.attemptsLeft > 0) otp.attemptsLeft--;
    if (otp.attemptsLeft == 0) {
      throw const ApiException(
        429,
        'Bạn đã nhập sai quá nhiều lần. Vui lòng bấm Gửi lại mã.',
        {},
        'OTP_MAX_ATTEMPTS_EXCEEDED',
      );
    }
    throw ApiException(
      400,
      'Mã OTP không đúng. Bạn còn ${otp.attemptsLeft} lần thử.',
      const {},
      'OTP_INVALID',
      {'remainingAttempts': otp.attemptsLeft},
    );
  }

  void resetPassword(String email, String code, String newPassword) {
    final account = _accountOf(email);
    _checkOtp(email, code, reset: true);
    account.password = newPassword;
  }

  void verifyOtp(String email, String code) {
    final account = _accountOf(email);
    _checkOtp(email, code, reset: false);
    account.verified = true;
  }

  /// [identifier] là tên đăng nhập hoặc email.
  AuthTokens login(String identifier, String password) {
    final account =
        _accounts[identifier] ??
        _accounts.values.where((a) => a.user.email == identifier).firstOrNull;
    final wait = account?.lockedUntil?.difference(_clock());
    if (account != null && wait != null && !wait.isNegative) {
      throw _locked(wait);
    }
    if (account == null || account.password != password) {
      if (account != null && ++account.wrongPasswords >= 5) {
        account.wrongPasswords = 0;
        account.lockedUntil = _clock().add(loginLock);
        throw _locked(loginLock);
      }
      throw const ApiException(
        401,
        'Tên đăng nhập hoặc mật khẩu không đúng.',
        {},
        'INVALID_CREDENTIALS',
      );
    }
    account.wrongPasswords = 0;
    if (!account.verified) {
      throw ApiException(
        403,
        'Tài khoản chưa được kích hoạt. Vui lòng nhập mã OTP.',
        const {},
        'ACCOUNT_NOT_ACTIVATED',
        {'email': account.user.email},
      );
    }
    return _tokensFor(account.user);
  }

  static ApiException _locked(Duration wait) => ApiException(
    429,
    'Bạn đã nhập sai 5 lần.',
    const {},
    'LOGIN_LOCKED',
    {'retryAfterSeconds': wait.inSeconds},
  );

  AuthTokens refresh(String token) {
    final username = userOfToken(token, type: 'refresh');
    if (username == null) {
      throw const ApiException(401, 'Phiên đăng nhập đã hết hạn.');
    }
    // Máy chủ demo mất dữ liệu khi khởi động lại nhưng vẫn nhận token cũ.
    return _tokensFor(_accounts[username]?.user ?? AppUser(username: username));
  }

  AppUser updateProfile(String token, ProfileUpdate data) {
    final username = userOfToken(token);
    if (username == null) {
      throw const ApiException(401, 'Phiên đăng nhập đã hết hạn.');
    }
    final phoneTaken =
        data.phone.isNotEmpty &&
        _accounts.values.any(
          (a) => a.user.username != username && a.user.phone == data.phone,
        );
    if (phoneTaken) {
      throw const ApiException(400, 'Thông tin hồ sơ chưa hợp lệ.', {
        'phone': 'Số điện thoại đã được dùng cho tài khoản khác',
      });
    }
    final account = _accounts[username];
    final old = account?.user ?? AppUser(username: username);
    final user = AppUser(
      username: username,
      fullName: old.fullName,
      email: old.email,
      phone: data.phone,
      birthDate: data.birthDate,
      gender: data.gender,
      avatar: data.avatar,
    );
    account?.user = user;
    return user;
  }

  AuthTokens _tokensFor(AppUser user) {
    final expires = DateTime.now().add(accessTokenLife);
    String token(String type, DateTime until) =>
        'demo|$type|${user.username}|${until.millisecondsSinceEpoch}|'
        '${_random.nextInt(1 << 30)}';
    return AuthTokens(
      accessToken: token('access', expires),
      refreshToken: token(
        'refresh',
        DateTime.now().add(const Duration(days: 7)),
      ),
      expiresAt: expires,
      user: user,
    );
  }

  String? userOfToken(String token, {String type = 'access'}) {
    final parts = token.split('|');
    if (parts.length != 5 || parts[0] != 'demo' || parts[1] != type) {
      return null;
    }
    final until = int.tryParse(parts[3]) ?? 0;
    return until > DateTime.now().millisecondsSinceEpoch ? parts[2] : null;
  }

  // ------------------------------------------------------------------ Kết nối

  void connect(String username, DemoSender send) {
    _senders[username] = send;
    _leaveTimers.remove(username)?.cancel();
    _leaveAt.remove(username);
    final room = _roomOf(username);
    if (room != null) {
      _roomChanged(room);
      _toOthers(room, username, HubEventName.memberChanged, {
        'username': username,
        'action': 'online',
      });
      _gameChanged(room);
    }
  }

  void disconnect(String username, DemoSender send) {
    if (_senders[username] != send) return;
    _senders.remove(username);
    final room = _roomOf(username);
    if (room == null) return;
    _roomChanged(room);
    _toOthers(room, username, HubEventName.memberChanged, {
      'username': username,
      'action': 'offline',
    });
    _waitForReturn(room, username);
    _gameChanged(room);
  }

  /// Giữ chỗ để người chơi quay lại, đồng hồ vẫn chạy. Quá thời gian chờ thì
  /// bị xử thua, nhưng còn trong phòng thêm một lúc để kịp xem kết quả.
  void _waitForReturn(_Room room, String username) {
    _leaveAt[username] = DateTime.now().add(leaveGrace);
    _leaveTimers[username] = Timer(leaveGrace, () {
      _leaveTimers.remove(username);
      _leaveAt.remove(username);
      if (!room.members.contains(username)) return;
      final game = room.game;
      if (game == null || game.result != null) {
        _leave(room, username);
        return;
      }
      _end(room, game, username == game.red ? 'black' : 'red', 'disconnect');
      _waitForReturn(room, username);
    });
  }

  void _send(String username, String event, Map<String, dynamic> data) =>
      _senders[username]?.call(event, data);

  void _toRoom(_Room room, String event, Map<String, dynamic> data) {
    for (final m in room.members) {
      _send(m, event, data);
    }
  }

  void _toOthers(
    _Room room,
    String except,
    String event,
    Map<String, dynamic> data,
  ) {
    for (final m in room.members) {
      if (m != except) _send(m, event, data);
    }
  }

  // --------------------------------------------------------------- Gọi từ Hub

  Object? invoke(String username, String method, List<Object?> args) {
    switch (method) {
      case HubMethod.getState:
        final room = _roomOf(username);
        return {
          'room': room == null ? null : _roomJson(room).toJson(),
          'messages': [
            for (final m in room?.messages ?? const <ChatMessage>[]) m.toJson(),
          ],
          'game': room?.game == null ? null : _snapshot(room!).toJson(),
        };

      case HubMethod.createRoom:
        _leaveCurrent(username);
        String code;
        do {
          code = (100000 + _random.nextInt(900000)).toString();
        } while (_rooms.containsKey(code));
        final room = _Room(
          code,
          RoomOptions.fromJson(Map.from(args[0]! as Map)),
        );
        room.members.add(username);
        _rooms[code] = room;
        return _roomJson(room).toJson();

      case HubMethod.joinRoom:
        return _join(
          username,
          args[0] as String,
          password: args.length > 1 ? args[1] as String : '',
        );

      case HubMethod.listRooms:
        return [
          for (final room in _rooms.values)
            RoomSummary(
              code: room.code,
              name: room.options.name,
              host: room.members.first,
              minutes: room.minutes,
              isPrivate: room.options.isPrivate,
              members: room.members.length,
              playing: room.game != null && room.game!.result == null,
            ).toJson(),
        ];

      case HubMethod.leaveRoom:
        _leaveCurrent(username);
        return null;

      case HubMethod.setReady:
        final room = _requireRoom(username);
        args[0] as bool
            ? room.ready.add(username)
            : room.ready.remove(username);
        _roomChanged(room);
        return null;

      case HubMethod.startGame:
        final room = _requireRoom(username);
        if (room.members.first != username) {
          throw const DemoError('Chỉ chủ phòng được bắt đầu ván.');
        }
        if (!_roomJson(room).allReady) {
          throw const DemoError('Cần đủ hai người và mọi người đã sẵn sàng.');
        }
        final last = room.game;
        // Ván sau đổi màu quân.
        final hostRed = last != null
            ? last.black == username
            : switch (room.options.hostColor) {
                'black' => false,
                'random' => _random.nextBool(),
                _ => true,
              };
        final guest = room.members.last;
        final game = _Game(
          _id('g'),
          hostRed ? username : guest,
          hostRed ? guest : username,
          room.minutes,
        );
        room.game = game;
        room.ready.clear();
        _armFlag(room, game);
        _roomChanged(room);
        _toRoom(room, HubEventName.gameStarted, _snapshot(room).toJson());
        return null;

      case HubMethod.inviteFriend:
        final room = _requireRoom(username);
        final target = args[0] as String;
        if (target == username) {
          throw const DemoError('Bạn không thể tự mời chính mình.');
        }
        if (room.members.length >= 2) {
          throw const DemoError('Phòng đã đủ người.');
        }
        if (!_senders.containsKey(target)) {
          throw DemoError('$target không tồn tại hoặc đang ngoại tuyến.');
        }
        if (_invites.values.any(
          (i) => i.$2 == target && i.$1.roomCode == room.code,
        )) {
          throw DemoError('Bạn đã mời $target, đang chờ trả lời.');
        }
        final invite = RoomInvite(
          id: _id('i'),
          from: username,
          roomCode: room.code,
          roomName: room.options.name,
          secondsLeft: inviteLife.inSeconds,
          minutes: room.minutes,
        );
        _invites[invite.id] = (invite, target);
        _inviteTimers[invite.id] = Timer(inviteLife, () {
          _inviteTimers.remove(invite.id);
          if (_invites.remove(invite.id) == null) return;
          for (final u in [username, target]) {
            _send(u, HubEventName.inviteExpired, {
              'id': invite.id,
              'username': target,
            });
          }
        });
        _send(target, HubEventName.inviteReceived, invite.toJson());
        return null;

      case HubMethod.respondInvite:
        final entry = _invites.remove(args[0]);
        _inviteTimers.remove(args[0])?.cancel();
        if (entry == null || entry.$2 != username) {
          throw const DemoError('Lời mời không còn hiệu lực.');
        }
        final accept = args[1] as bool;
        Map<String, dynamic>? result;
        if (accept) {
          try {
            result = _join(username, entry.$1.roomCode, invited: true);
          } on DemoError {
            throw const DemoError('Lời mời không còn hiệu lực.');
          }
        }
        _send(entry.$1.from, HubEventName.inviteAnswered, {
          'username': username,
          'accepted': accept,
        });
        return result;

      case HubMethod.sendMessage:
        final room = _requireRoom(username);
        final text = (args[0] as String).trim();
        if (text.isEmpty) return null;
        if (text.length > 500) throw const DemoError('Tin nhắn quá dài.');
        if (!room.options.allowTextChat) {
          throw const DemoError('Phòng này đã tắt chat.');
        }
        final message = ChatMessage(
          id: _id('m'),
          sender: username,
          text: text,
          sentAt: DateTime.now(),
        );
        room.messages.add(message);
        _toRoom(room, HubEventName.messageReceived, message.toJson());
        return null;

      case HubMethod.recallMessage:
        final room = _requireRoom(username);
        final i = room.messages.indexWhere(
          (m) => m.id == args[0] && m.sender == username,
        );
        if (i < 0) throw const DemoError('Không thu hồi được tin nhắn này.');
        room.messages[i] = room.messages[i].asRecalled();
        _toRoom(room, HubEventName.messageRecalled, {'id': args[0]});
        return null;

      case HubMethod.makeMove:
        final (room, game) = _requireGame(username, args[0]);
        final move = Move(
          (args[1] as num).toInt(),
          (args[2] as num).toInt(),
          (args[3] as num).toInt(),
          (args[4] as num).toInt(),
        );
        _makeMove(room, game, username, move);
        return null;

      case HubMethod.resign:
        final (room, game) = _requireGame(username, args[0]);
        _end(room, game, username == game.red ? 'black' : 'red', 'resign');
        return null;

      case HubMethod.offerDraw:
        final (room, game) = _requireGame(username, args[0]);
        if (game.drawOfferFrom != null) {
          throw const DemoError('Đang chờ trả lời một đề nghị hòa.');
        }
        final wait = game.drawWait(username);
        if (wait > 0) {
          throw DemoError('Đi thêm $wait nước nữa mới đề nghị lại được.');
        }
        game.drawOfferFrom = username;
        game.movesAtOffer[username] = game.movesOf(username);
        game.drawOfferUntil = DateTime.now().add(drawLife);
        game.drawTimer = Timer(drawLife, () => _declineDraw(room, game));
        _gameChanged(room);
        return null;

      case HubMethod.respondDraw:
        final (room, game) = _requireGame(username, args[0]);
        final from = game.drawOfferFrom;
        if (from == null || from == username) {
          throw const DemoError('Không có đề nghị hòa nào.');
        }
        if (args[1] as bool) {
          _end(room, game, 'draw', 'draw');
        } else {
          _declineDraw(room, game);
        }
        return null;

      case HubMethod.sendCallSignal:
        final room = _requireRoom(username);
        _toOthers(room, username, HubEventName.callSignal, {
          'from': username,
          'type': args[0],
          'payload': args[1],
        });
        return null;
    }
    throw DemoError('Không có hàm $method.');
  }

  // -------------------------------------------------------------------- Phòng

  _Room? _roomOf(String username) =>
      _rooms.values.where((r) => r.members.contains(username)).firstOrNull;

  _Room _requireRoom(String username) =>
      _roomOf(username) ?? (throw const DemoError('Bạn chưa vào phòng nào.'));

  (_Room, _Game) _requireGame(String username, Object? gameId) {
    final room = _requireRoom(username);
    final game = room.game;
    if (game == null || game.id != gameId || game.result != null) {
      throw const DemoError('Ván đấu đã kết thúc.');
    }
    return (room, game);
  }

  Map<String, dynamic> _join(
    String username,
    String code, {
    String password = '',
    bool invited = false,
  }) {
    final room = _rooms[code];
    if (room == null) throw const DemoError('Không tìm thấy phòng này.');
    if (!room.members.contains(username)) {
      if (room.members.length >= 2) throw const DemoError('Phòng đã đủ người.');
      final options = room.options;
      if (options.isPrivate && !invited && password != options.password) {
        throw DemoError(
          password.isEmpty
              ? 'Phòng này cần mật khẩu.'
              : 'Mật khẩu phòng không đúng.',
        );
      }
      _leaveCurrent(username);
      room.members.add(username);
      _toOthers(room, username, HubEventName.memberChanged, {
        'username': username,
        'action': 'joined',
      });
      _roomChanged(room);
    }
    return _roomJson(room).toJson();
  }

  /// Đóng phòng, mọi người trong phòng về sảnh.
  void closeRoom(String code) {
    final room = _rooms.remove(code);
    if (room == null) return;
    room.game?.flag?.cancel();
    room.game?.drawTimer?.cancel();
    _toRoom(room, HubEventName.roomClosed, {'code': code});
  }

  void _leaveCurrent(String username) {
    final room = _roomOf(username);
    if (room != null) _leave(room, username);
  }

  void _leave(_Room room, String username) {
    final game = room.game;
    if (game != null && game.result == null) {
      // Rời phòng khi đang đấu tính là đầu hàng.
      _end(room, game, username == game.red ? 'black' : 'red', 'resign');
    }
    room.members.remove(username);
    room.ready.clear();
    if (room.members.isEmpty) {
      _rooms.remove(room.code);
      return;
    }
    _toRoom(room, HubEventName.memberChanged, {
      'username': username,
      'action': 'left',
    });
    _roomChanged(room);
  }

  Room _roomJson(_Room room) => Room(
    code: room.code,
    options: room.options,
    members: [
      for (final m in room.members)
        RoomMember(
          username: m,
          isHost: m == room.members.first,
          isReady: room.ready.contains(m),
          isOnline: _senders.containsKey(m),
        ),
    ],
  );

  void _roomChanged(_Room room) =>
      _toRoom(room, HubEventName.roomUpdated, _roomJson(room).toJson());

  // ------------------------------------------------------------------- Ván đấu

  GameSnapshot _snapshot(_Room room) {
    final game = room.game!;
    final elapsed = game.result == null
        ? DateTime.now().difference(game.turnStarted).inMilliseconds
        : 0;
    return GameSnapshot(
      gameId: game.id,
      red: game.red,
      black: game.black,
      minutes: game.minutes,
      moves: List.of(game.moves),
      redMs: max(0, game.redMs - (game.redTurn ? elapsed : 0)),
      blackMs: max(0, game.blackMs - (game.redTurn ? 0 : elapsed)),
      result: game.result,
      reason: game.reason,
      drawOfferFrom: game.drawOfferFrom,
      drawOfferMs: game.drawOfferFrom == null
          ? 0
          : game.drawOfferUntil.difference(DateTime.now()).inMilliseconds,
      drawWaitMoves: {
        for (final u in [game.red, game.black]) u: game.drawWait(u),
      },
      waitMs: {
        for (final u in [game.red, game.black])
          if (_leaveAt[u] case final at?)
            u: at.difference(DateTime.now()).inMilliseconds,
      },
      offline: [
        for (final u in [game.red, game.black])
          if (!_senders.containsKey(u)) u,
      ],
    );
  }

  void _gameChanged(_Room room) {
    if (room.game == null) return;
    _toRoom(room, HubEventName.gameUpdated, _snapshot(room).toJson());
  }

  void _makeMove(_Room room, _Game game, String username, Move move) {
    final red = username == game.red;
    if (red != game.redTurn) throw const DemoError('Chưa đến lượt của bạn.');

    final board = XiangqiRules.toBoard(game.pieces);
    final piece = board[move.from];
    if (piece == 0 ||
        (piece > 0) != red ||
        !XiangqiRules.legalTargets(board, move.from).contains(move.to)) {
      throw const DemoError('Nước đi không hợp lệ.');
    }

    _spendTime(game);
    game.pieces = XiangqiRules.applyToPieces(game.pieces, move);
    game.moves.add(move);
    // Đi nước tiếp theo thay vì trả lời thì coi như từ chối hòa.
    if (game.drawOfferFrom != null && game.drawOfferFrom != username) {
      _declineDraw(room, game, notify: false);
    }

    final next = XiangqiRules.toBoard(game.pieces);
    if (!XiangqiRules.hasLegalMove(next, !red)) {
      _end(
        room,
        game,
        red ? 'red' : 'black',
        XiangqiRules.isInCheck(next, !red) ? 'checkmate' : 'stalemate',
      );
    } else {
      _armFlag(room, game);
      _gameChanged(room);
    }
  }

  void _declineDraw(_Room room, _Game game, {bool notify = true}) {
    final from = game.drawOfferFrom;
    if (from == null) return;
    game.drawTimer?.cancel();
    game.drawOfferFrom = null;
    if (notify) _gameChanged(room);
    _send(from, HubEventName.drawDeclined, {
      'username': from == game.red ? game.black : game.red,
    });
  }

  void _spendTime(_Game game) {
    final now = DateTime.now();
    final elapsed = now.difference(game.turnStarted).inMilliseconds;
    if (game.minutes == 0) return;
    if (game.redTurn) {
      game.redMs = max(0, game.redMs - elapsed);
    } else {
      game.blackMs = max(0, game.blackMs - elapsed);
    }
    game.turnStarted = now;
  }

  void _armFlag(_Room room, _Game game) {
    game.flag?.cancel();
    if (game.minutes == 0) return;
    final left = game.redTurn ? game.redMs : game.blackMs;
    game.flag = Timer(Duration(milliseconds: left), () {
      _end(room, game, game.redTurn ? 'black' : 'red', 'timeout');
    });
  }

  void _end(_Room room, _Game game, String result, String reason) {
    if (game.result != null) return;
    game.flag?.cancel();
    game.drawTimer?.cancel();
    if (reason != 'checkmate' && reason != 'stalemate') _spendTime(game);
    game.result = result;
    game.reason = reason;
    game.drawOfferFrom = null;
    _gameChanged(room);
  }

  void dispose() {
    for (final t in _leaveTimers.values) {
      t.cancel();
    }
    for (final t in _inviteTimers.values) {
      t.cancel();
    }
    for (final r in _rooms.values) {
      r.game?.flag?.cancel();
      r.game?.drawTimer?.cancel();
    }
  }
}
