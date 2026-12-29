import 'dart:async';
import 'dart:convert';

import 'package:co_tuong_backend/models/bot_game_model.dart';
import 'package:co_tuong_backend/models/chat_message_model.dart';
import 'package:co_tuong_backend/models/match_history_model.dart';
import 'package:co_tuong_backend/models/move_history_model.dart';
import 'package:co_tuong_backend/models/otp_model.dart';
import 'package:co_tuong_backend/models/profile_model.dart';
import 'package:co_tuong_backend/models/refresh_token_model.dart';
import 'package:co_tuong_backend/models/room_invitation_model.dart';
import 'package:co_tuong_backend/models/room_member_model.dart';
import 'package:co_tuong_backend/models/room_model.dart';
import 'package:co_tuong_backend/models/saved_game_model.dart';
import 'package:co_tuong_backend/models/user_model.dart';
import 'package:co_tuong_backend/repositories/interfaces.dart';
import 'package:co_tuong_backend/services/otp_delivery_service.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class FakeClock {
  DateTime current;

  FakeClock(DateTime initial) : current = initial.toUtc();

  DateTime call() => current;

  void advance(Duration delta) {
    current = current.add(delta);
  }
}

class DeliveredOtpRecord {
  final String email;
  final String code;
  final OtpPurpose purpose;
  final DateTime expiresAt;

  const DeliveredOtpRecord({
    required this.email,
    required this.code,
    required this.purpose,
    required this.expiresAt,
  });
}

class FakeOtpDeliveryService implements OtpDeliveryService {
  final List<DeliveredOtpRecord> deliveries = [];

  @override
  Future<void> deliverOtp({
    required String email,
    required String code,
    required OtpPurpose purpose,
    required DateTime expiresAt,
  }) async {
    deliveries.add(
      DeliveredOtpRecord(
        email: email,
        code: code,
        purpose: purpose,
        expiresAt: expiresAt,
      ),
    );
  }
}

class InMemoryUserRepository implements UserRepository {
  final Map<String, UserModel> store = {};

  void seed(UserModel user) {
    store[user.id] = user;
  }

  @override
  Future<UserModel?> findById(String id) async => store[id];

  @override
  Future<UserModel?> findByUsernameOrEmail(String identifier) async {
    final trimmed = identifier.trim();
    final lower = trimmed.toLowerCase();
    for (final user in store.values) {
      if (user.username == trimmed || user.email.toLowerCase() == lower) {
        return user;
      }
    }
    return null;
  }

  @override
  Future<UserModel?> findByEmail(String email) async {
    final lower = email.trim().toLowerCase();
    for (final user in store.values) {
      if (user.email.toLowerCase() == lower) {
        return user;
      }
    }
    return null;
  }

  @override
  Future<UserModel?> findByUsernameIgnoreCase(String username) async {
    final lower = username.trim().toLowerCase();
    for (final user in store.values) {
      if (user.username.toLowerCase() == lower) {
        return user;
      }
    }
    return null;
  }

  @override
  Future<bool> create(UserModel user) async {
    final taken = store.values.any(
      (other) =>
          other.username.toLowerCase() == user.username.toLowerCase() ||
          other.email.toLowerCase() == user.email.toLowerCase(),
    );
    if (taken) {
      return false;
    }
    store[user.id] = user;
    return true;
  }

  @override
  Future<void> activate(String userId, DateTime activatedAt) async {
    final user = store[userId];
    if (user != null) {
      store[userId] = user.copyWith(
        status: UserStatus.active,
        activatedAt: activatedAt,
        updatedAt: activatedAt,
      );
    }
  }

  @override
  Future<void> updatePasswordHash(
    String userId,
    String passwordHash,
    DateTime updatedAt,
  ) async {
    final user = store[userId];
    if (user != null) {
      store[userId] = user.copyWith(
        passwordHash: passwordHash,
        updatedAt: updatedAt,
      );
    }
  }

  @override
  Future<List<UserModel>> findDeactivatedBefore(DateTime cutoff) async {
    final utcCutoff = cutoff.toUtc();
    return store.values
        .where(
          (user) =>
              user.status == UserStatus.deactive &&
              !user.createdAt.toUtc().isAfter(utcCutoff),
        )
        .toList();
  }

  @override
  Future<int> deleteByIds(List<String> userIds) async {
    var removed = 0;
    for (final id in userIds) {
      if (store.remove(id) != null) {
        removed++;
      }
    }
    return removed;
  }
}

class InMemoryProfileRepository implements ProfileRepository {
  final Map<String, ProfileModel> storeByUserId = {};

  void seed(ProfileModel profile) {
    storeByUserId[profile.userId] = profile;
  }

  @override
  Future<ProfileModel?> findByUserId(String userId) async =>
      storeByUserId[userId];

  @override
  Future<void> upsert(ProfileModel profile) async {
    storeByUserId[profile.userId] = profile;
  }

  @override
  Future<int> deleteByUserIds(List<String> userIds) async {
    var removed = 0;
    for (final userId in userIds) {
      if (storeByUserId.remove(userId) != null) {
        removed++;
      }
    }
    return removed;
  }
}

class InMemoryOtpRepository implements OtpRepository {
  final List<OtpModel> store = [];

  @override
  Future<OtpModel> create(OtpModel otp) async {
    store.add(otp);
    return otp;
  }

  @override
  Future<OtpModel?> findLatestByEmailAndPurpose(
    String email,
    OtpPurpose purpose,
  ) async {
    final lower = email.trim().toLowerCase();
    final matches = store
        .where(
          (item) =>
              item.email.toLowerCase() == lower && item.purpose == purpose,
        )
        .toList();
    if (matches.isEmpty) {
      return null;
    }
    matches.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return matches.first;
  }

  @override
  Future<void> invalidateActiveByUserAndPurpose(
    String userId,
    OtpPurpose purpose,
  ) async {
    for (var i = 0; i < store.length; i++) {
      final item = store[i];
      if (item.userId == userId &&
          item.purpose == purpose &&
          !item.isUsed &&
          !item.isLocked) {
        store[i] = item.copyWith(isLocked: true);
      }
    }
  }

  @override
  Future<void> incrementFailedAttempts(String otpId, {required bool lock}) async {
    for (var i = 0; i < store.length; i++) {
      if (store[i].id == otpId) {
        store[i] = store[i].copyWith(
          failedAttempts: store[i].failedAttempts + 1,
          isLocked: lock ? true : store[i].isLocked,
        );
        return;
      }
    }
  }

  @override
  Future<void> markUsed(String otpId) async {
    for (var i = 0; i < store.length; i++) {
      if (store[i].id == otpId) {
        store[i] = store[i].copyWith(isUsed: true);
        return;
      }
    }
  }

  @override
  Future<int> deleteByUserIds(List<String> userIds) async {
    final idSet = userIds.toSet();
    final before = store.length;
    store.removeWhere((item) => idSet.contains(item.userId));
    return before - store.length;
  }
}

class InMemoryRefreshTokenRepository implements RefreshTokenRepository {
  final Map<String, RefreshTokenModel> store = {};

  @override
  Future<RefreshTokenModel> create(RefreshTokenModel token) async {
    store[token.id] = token;
    return token;
  }

  @override
  Future<RefreshTokenModel?> findByTokenHash(String tokenHash) async {
    for (final item in store.values) {
      if (item.tokenHash == tokenHash) {
        return item;
      }
    }
    return null;
  }

  @override
  Future<void> revokeById(String id, DateTime revokedAt) async {
    final existing = store[id];
    if (existing != null) {
      store[id] = existing.copyWith(revokedAt: revokedAt);
    }
  }

  @override
  Future<void> revokeByTokenHash(String tokenHash, DateTime revokedAt) async {
    for (final entry in store.entries) {
      if (entry.value.tokenHash == tokenHash) {
        store[entry.key] = entry.value.copyWith(revokedAt: revokedAt);
        return;
      }
    }
  }

  @override
  Future<void> revokeAllByUserId(String userId, DateTime revokedAt) async {
    for (final key in store.keys.toList()) {
      final token = store[key]!;
      if (token.userId == userId && token.revokedAt == null) {
        store[key] = token.copyWith(revokedAt: revokedAt);
      }
    }
  }
}

class InMemoryRoomRepository implements RoomRepository {
  final Map<String, RoomModel> store = {};

  void seed(RoomModel room) {
    store[room.id] = room;
  }

  @override
  Future<RoomModel?> findById(String id) async => store[id];

  @override
  Future<RoomModel?> findByRoomCode(String roomCode) async {
    for (final room in store.values) {
      if (room.roomCode == roomCode) {
        return room;
      }
    }
    return null;
  }

  @override
  Future<bool> create(RoomModel room) async {
    if (await findByRoomCode(room.roomCode) != null) {
      return false;
    }
    store[room.id] = room;
    return true;
  }

  @override
  Future<List<RoomModel>> findNotClosed() async => store.values
      .where((room) => room.status != RoomStatus.closed)
      .toList();

  @override
  Future<void> updateHost(String roomId, String hostUserId) async {
    final room = store[roomId];
    if (room != null) {
      store[roomId] = room.copyWith(hostUserId: hostUserId);
    }
  }

  @override
  Future<void> touch(String roomId, DateTime activityAt) async {
    final room = store[roomId];
    if (room != null) {
      store[roomId] = room.copyWith(lastActivityAt: activityAt);
    }
  }

  @override
  Future<void> updateStatus(
    String roomId,
    RoomStatus status, {
    DateTime? startedAt,
    DateTime? endedAt,
    String? winnerSide,
    String? endReason,
  }) async {
    final room = store[roomId];
    if (room != null) {
      store[roomId] = room.copyWith(
        status: status,
        startedAt: startedAt,
        endedAt: endedAt,
        winnerSide: winnerSide,
        endReason: endReason,
      );
    }
  }
}

class InMemoryRoomMemberRepository implements RoomMemberRepository {
  final Map<String, RoomMemberModel> store = {};

  String _key(String roomId, String userId) => '$roomId::$userId';

  void seed(RoomMemberModel member) {
    store[_key(member.roomId, member.userId)] = member;
  }

  @override
  Future<List<RoomMemberModel>> findByRoomId(String roomId) async {
    final result = store.values
        .where((member) => member.roomId == roomId)
        .toList();
    result.sort((a, b) => a.joinedAt.compareTo(b.joinedAt));
    return result;
  }

  @override
  Future<RoomMemberModel?> findByRoomAndUser(
    String roomId,
    String userId,
  ) async {
    return store[_key(roomId, userId)];
  }

  @override
  Future<List<RoomMemberModel>> findByUserId(String userId) async {
    return store.values.where((member) => member.userId == userId).toList();
  }

  @override
  Future<RoomMemberModel> upsert(RoomMemberModel member) async {
    final key = _key(member.roomId, member.userId);
    final existing = store[key];
    final next = existing == null
        ? member
        : existing.copyWith(
            role: member.role,
            isReady: member.isReady,
            connectionStatus: member.connectionStatus,
            disconnectedAt: member.disconnectedAt,
            clearDisconnectedAt: member.disconnectedAt == null,
          );
    store[key] = next;
    return next;
  }

  @override
  Future<void> remove(String roomId, String userId) async {
    store.remove(_key(roomId, userId));
  }

  @override
  Future<void> updateReady(String roomId, String userId, bool isReady) async {
    final key = _key(roomId, userId);
    final existing = store[key];
    if (existing != null) {
      store[key] = existing.copyWith(isReady: isReady);
    }
  }

  @override
  Future<void> updateConnectionStatus(
    String roomId,
    String userId,
    ConnectionStatus status, {
    DateTime? disconnectedAt,
  }) async {
    final key = _key(roomId, userId);
    final existing = store[key];
    if (existing != null) {
      store[key] = existing.copyWith(
        connectionStatus: status,
        disconnectedAt: status == ConnectionStatus.disconnected
            ? (disconnectedAt ?? DateTime.now().toUtc())
            : null,
        clearDisconnectedAt: status == ConnectionStatus.connected,
      );
    }
  }
}

class InMemoryRoomInvitationRepository implements RoomInvitationRepository {
  final Map<String, RoomInvitationModel> store = {};

  @override
  Future<RoomInvitationModel> create(RoomInvitationModel invitation) async {
    store[invitation.id] = invitation;
    return invitation;
  }

  @override
  Future<RoomInvitationModel?> findById(String id) async => store[id];

  @override
  Future<RoomInvitationModel?> findPendingByRoomAndReceiver(
    String roomId,
    String receiverId,
  ) async {
    for (final item in store.values) {
      if (item.roomId == roomId &&
          item.receiverId == receiverId &&
          item.status == InvitationStatus.pending) {
        return item;
      }
    }
    return null;
  }

  @override
  Future<List<RoomInvitationModel>> findPendingByReceiver(
    String receiverId,
  ) async {
    return store.values
        .where(
          (item) =>
              item.receiverId == receiverId &&
              item.status == InvitationStatus.pending,
        )
        .toList();
  }

  @override
  Future<void> updateStatus(
    String invitationId,
    InvitationStatus status,
    DateTime respondedAt,
  ) async {
    final existing = store[invitationId];
    if (existing != null) {
      store[invitationId] = existing.copyWith(
        status: status,
        respondedAt: respondedAt,
      );
    }
  }
}

class InMemoryMatchHistoryRepository implements MatchHistoryRepository {
  final Map<String, MatchHistoryModel> store = {};

  @override
  Future<MatchHistoryModel> create(MatchHistoryModel match) async {
    store[match.id] = match;
    return match;
  }

  @override
  Future<MatchHistoryModel?> findById(String id) async => store[id];

  @override
  Future<MatchHistoryModel?> findOngoingByRoomId(String roomId) async {
    for (final match in store.values) {
      if (match.roomId == roomId && match.result == MatchResult.ongoing) {
        return match;
      }
    }
    return null;
  }

  @override
  Future<void> finalizeMatch(
    String matchId, {
    required MatchResult result,
    required MatchEndReason endReason,
    required DateTime endedAt,
    int moveCount = 0,
  }) async {
    final existing = store[matchId];
    if (existing != null && existing.result == MatchResult.ongoing) {
      store[matchId] = existing.copyWith(
        result: result,
        endReason: endReason,
        endedAt: endedAt,
        moveCount: moveCount,
      );
    }
  }
}

class InMemoryMoveHistoryRepository implements MoveHistoryRepository {
  final List<MoveHistoryModel> store = [];

  @override
  Future<MoveHistoryModel> create(MoveHistoryModel move) async {
    store.add(move);
    return move;
  }

  @override
  Future<List<MoveHistoryModel>> findByMatchId(String matchId) async {
    final moves = store.where((move) => move.matchId == matchId).toList();
    moves.sort((a, b) => a.moveNumber.compareTo(b.moveNumber));
    return moves;
  }
}

class InMemorySavedGameRepository implements SavedGameRepository {
  final Map<String, SavedGameModel> store = {};

  @override
  Future<SavedGameModel?> findByMatchId(String matchId) async => store[matchId];

  @override
  Future<List<SavedGameModel>> findByPlayer(String userId) async =>
      store.values.where((game) => game.hasPlayer(userId)).toList();

  @override
  Future<void> upsert(SavedGameModel game) async {
    store[game.matchId] = game;
  }

  @override
  Future<void> delete(String matchId) async {
    store.remove(matchId);
  }
}

class InMemoryChatRepository implements ChatRepository {
  final List<ChatMessageModel> store = [];

  @override
  Future<void> insert(ChatMessageModel message) async {
    store.add(message);
  }

  @override
  Future<ChatMessageModel?> findById(String id) async {
    for (final message in store) {
      if (message.id == id) {
        return message;
      }
    }
    return null;
  }

  @override
  Future<void> markRecalled(String id) async {
    for (var i = 0; i < store.length; i++) {
      if (store[i].id == id) {
        store[i] = store[i].recall();
      }
    }
  }

  @override
  Future<List<ChatMessageModel>> findRecent(
    String roomId, {
    required int limit,
    int? beforeSeq,
  }) async {
    final matches = store
        .where(
          (message) =>
              message.roomId == roomId &&
              (beforeSeq == null || message.seq < beforeSeq),
        )
        .toList()
      ..sort((a, b) => a.seq.compareTo(b.seq));
    final skip = matches.length > limit ? matches.length - limit : 0;
    return matches.sublist(skip);
  }
}

class InMemoryBotGameRepository implements BotGameRepository {
  final Map<String, BotGameModel> store = {};

  @override
  Future<BotGameModel?> findById(String id) async => store[id];

  @override
  Future<List<BotGameModel>> findByUser(String userId) async =>
      store.values.where((game) => game.userId == userId).toList();

  @override
  Future<List<BotGameModel>> findActive() async => store.values
      .where((game) => game.status == BotGameStatus.active)
      .toList();

  @override
  Future<void> upsert(BotGameModel game) async {
    store[game.id] = game;
  }

  @override
  Future<void> delete(String id) async {
    store.remove(id);
  }
}

class FakeWebSocketSink implements WebSocketSink {
  final StreamSink<dynamic> _inner;
  final VoidCallback _onClose;

  FakeWebSocketSink(this._inner, this._onClose);

  @override
  void add(dynamic data) => _inner.add(data);

  @override
  void addError(Object error, [StackTrace? stackTrace]) =>
      _inner.addError(error, stackTrace);

  @override
  Future<dynamic> addStream(Stream<dynamic> stream) => _inner.addStream(stream);

  @override
  Future<dynamic> close([int? closeCode, String? closeReason]) {
    _onClose();
    return _inner.close();
  }

  @override
  Future<dynamic> get done => _inner.done;
}

typedef VoidCallback = void Function();

class FakeWebSocketChannel with StreamChannelMixin<dynamic>
    implements WebSocketChannel {
  final StreamController<dynamic> incoming = StreamController<dynamic>();
  final StreamController<dynamic> outgoing =
      StreamController<dynamic>.broadcast(sync: true);
  final List<Map<String, dynamic>> receivedEvents = [];
  late final FakeWebSocketSink _sink;
  bool closed = false;

  FakeWebSocketChannel() {
    outgoing.stream.listen((raw) {
      if (raw is String) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          receivedEvents.add(decoded);
        }
      }
    });
    _sink = FakeWebSocketSink(outgoing.sink, () {
      closed = true;
    });
  }

  void sendFromClient(String event, Map<String, dynamic> data) {
    incoming.add(jsonEncode({'event': event, 'data': data}));
  }

  Future<void> disconnectFromClient() async {
    closed = true;
    await incoming.close();
  }

  Future<Map<String, dynamic>> waitForEvent(
    String eventName, {
    int skipCount = 0,
    Duration timeout = const Duration(seconds: 2),
  }) async {
    var seen = 0;
    for (final item in receivedEvents) {
      if (item['event'] == eventName) {
        if (seen == skipCount) {
          return item;
        }
        seen++;
      }
    }

    final completer = Completer<Map<String, dynamic>>();
    late final StreamSubscription<dynamic> sub;
    sub = outgoing.stream.listen((raw) {
      if (raw is String) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic> && decoded['event'] == eventName) {
          if (seen == skipCount) {
            if (!completer.isCompleted) {
              completer.complete(decoded);
            }
            unawaited(sub.cancel());
          } else {
            seen++;
          }
        }
      }
    });

    return completer.future.timeout(timeout, onTimeout: () {
      unawaited(sub.cancel());
      throw TimeoutException('Timed out waiting for event "$eventName".');
    });
  }

  @override
  int? get closeCode => closed ? 1000 : null;

  @override
  String? get closeReason => closed ? 'closed' : null;

  @override
  String? get protocol => null;

  @override
  Future<void> get ready => Future<void>.value();

  @override
  WebSocketSink get sink => _sink;

  @override
  Stream<dynamic> get stream => incoming.stream;
}
