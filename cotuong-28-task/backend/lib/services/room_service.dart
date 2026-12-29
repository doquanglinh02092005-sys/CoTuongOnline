import 'dart:math';

import 'package:uuid/uuid.dart';

import '../cache/room_board_cache.dart';
import '../cache/room_game_state.dart';
import '../models/api_error.dart';
import '../models/chess_models.dart';
import '../models/match_history_model.dart';
import '../models/room_member_model.dart';
import '../models/room_model.dart';
import '../repositories/interfaces.dart';
import 'keyed_lock.dart';
import 'match_history_service.dart';
import 'password_service.dart';

class RoomSnapshot {
  final RoomModel room;
  final List<RoomMemberModel> members;
  final RoomGameState? gameState;

  const RoomSnapshot({
    required this.room,
    required this.members,
    this.gameState,
  });

  Map<String, dynamic> toJson({DateTime? now}) {
    return {
      'room': room.toJson(),
      'members': members.map((member) => member.toJson()).toList(),
      'gameState': gameState?.toSnapshotJson(now: now),
    };
  }
}

/// Input of the create room screen (MC-34).
class CreateRoomRequest {
  static const Set<int> allowedMinutes = {5, 10, 15, 30};

  final String name;
  final bool isPrivate;
  final String? password;

  /// Null means unlimited.
  final int? timeMinutes;
  final ChessSide color;
  final bool allowTextChat;
  final bool allowVideoChat;

  const CreateRoomRequest({
    required this.name,
    this.isPrivate = false,
    this.password,
    this.timeMinutes = 10,
    this.color = ChessSide.red,
    this.allowTextChat = true,
    this.allowVideoChat = true,
  });

  factory CreateRoomRequest.fromJson(Map<String, dynamic> json) {
    final errors = <String, String>{};
    final name = json['name'];
    final type = json['type'] ?? 'public';
    final password = json['password'];
    final color = json['color'] ?? 'red';
    final time = json.containsKey('timeMinutes') ? json['timeMinutes'] : 10;

    if (name is! String) {
      errors['name'] = 'Tên phòng không được để trống.';
    }
    if (type != 'public' && type != 'private') {
      errors['type'] = 'Loại phòng không hợp lệ.';
    }
    if (color != 'red' && color != 'black') {
      errors['color'] = 'Màu quân không hợp lệ.';
    }
    if (time != null && time is! int) {
      errors['timeMinutes'] = 'Thời gian không hợp lệ.';
    }
    if (errors.isNotEmpty) {
      throw invalid(errors);
    }

    return CreateRoomRequest(
      name: name is String ? name : '',
      isPrivate: type == 'private',
      password: password is String ? password : null,
      timeMinutes: time is int && time != 0 ? time : null,
      color: color == 'black' ? ChessSide.black : ChessSide.red,
      allowTextChat: json['allowTextChat'] != false,
      allowVideoChat: json['allowVideoChat'] != false,
    );
  }

  static ApiException invalid(Map<String, String> fields) {
    return ApiException(
      statusCode: 400,
      code: 'VALIDATION_ERROR',
      message: fields.values.first,
      details: {'fields': fields},
    );
  }
}

class ClosedRoom {
  final String roomId;
  final String userId;

  const ClosedRoom(this.roomId, this.userId);
}

class RoomService {
  static const String _codeAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  final RoomRepository roomRepository;
  final RoomMemberRepository roomMemberRepository;
  final RoomBoardCache roomBoardCache;
  final MatchHistoryService matchHistoryService;
  final PasswordService passwordService;
  final Uuid _uuid;
  final DateTime Function() _clock;
  final String Function() _newRoomCode;
  final KeyedLock _userLock = KeyedLock();
  final KeyedLock _roomLock = KeyedLock();

  RoomService({
    required this.roomRepository,
    required this.roomMemberRepository,
    required this.roomBoardCache,
    required this.matchHistoryService,
    this.passwordService = const PasswordService(),
    Uuid? uuid,
    DateTime Function()? clock,
    String Function()? codeGenerator,
  })  : _uuid = uuid ?? const Uuid(),
        _clock = clock ?? (() => DateTime.now().toUtc()),
        _newRoomCode = codeGenerator ?? _randomCode;

  static String _randomCode() {
    final random = Random.secure();
    return List.generate(
      6,
      (_) => _codeAlphabet[random.nextInt(_codeAlphabet.length)],
    ).join();
  }

  Future<RoomSnapshot> getRoomSnapshot(String roomId) async {
    final room = await _requireRoom(roomId);
    final members = await roomMemberRepository.findByRoomId(roomId);
    final gameState = roomBoardCache.get(roomId);
    return RoomSnapshot(room: room, members: members, gameState: gameState);
  }

  /// The waiting, full or playing room this user belongs to, if any.
  Future<String?> openRoomIdOf(String userId) async {
    final memberships = await roomMemberRepository.findByUserId(userId);
    for (final member in memberships) {
      final room = await roomRepository.findById(member.roomId);
      if (room != null && room.status.isOpen) {
        return room.id;
      }
    }
    return null;
  }

  /// MC-34. The creator becomes the host and the first member.
  Future<RoomSnapshot> createRoom(String userId, CreateRoomRequest request) {
    final name = request.name.trim();
    final errors = <String, String>{};
    if (name.runes.length < 5 || name.runes.length > 50) {
      errors['name'] = 'Tên phòng từ 5 đến 50 ký tự.';
    }
    final minutes = request.timeMinutes;
    if (minutes != null && !CreateRoomRequest.allowedMinutes.contains(minutes)) {
      errors['timeMinutes'] =
          'Thời gian chỉ nhận 5, 10, 15, 30 phút hoặc không giới hạn.';
    }
    final password = request.password ?? '';
    if (request.isPrivate && (password.length < 4 || password.length > 16)) {
      errors['password'] = 'Phòng riêng tư cần mật khẩu 4–16 ký tự.';
    }
    if (errors.isNotEmpty) {
      throw CreateRoomRequest.invalid(errors);
    }
    final passwordHash =
        request.isPrivate ? passwordService.hashPassword(password) : null;

    return _userLock.synchronized(userId, () async {
      if (await openRoomIdOf(userId) != null) {
        throw _alreadyInRoom();
      }
      await _leaveFinishedRooms(userId);

      final now = _clock();
      RoomModel? created;
      for (var attempt = 0; attempt < 20 && created == null; attempt++) {
        final candidate = RoomModel(
          id: _uuid.v4(),
          roomCode: _newRoomCode(),
          hostUserId: userId,
          status: RoomStatus.waiting,
          createdAt: now,
          lastActivityAt: now,
          timeControlSeconds: (minutes ?? 0) * 60,
          name: name,
          isPrivate: request.isPrivate,
          passwordHash: passwordHash,
          allowTextChat: request.allowTextChat,
          allowVideoChat: request.allowVideoChat,
        );
        if (await roomRepository.findByRoomCode(candidate.roomCode) == null &&
            await roomRepository.create(candidate)) {
          created = candidate;
        }
      }
      if (created == null) {
        throw const ApiException(
          statusCode: 503,
          code: 'ROOM_CODE_UNAVAILABLE',
          message: 'Không tạo được mã phòng, vui lòng thử lại.',
        );
      }

      await roomMemberRepository.upsert(
        RoomMemberModel(
          id: _uuid.v4(),
          roomId: created.id,
          userId: userId,
          role: request.color == ChessSide.red
              ? RoomMemberRole.red
              : RoomMemberRole.black,
          joinedAt: now,
        ),
      );
      return getRoomSnapshot(created.id);
    });
  }

  /// MC-35. Public rooms that are still open, newest first.
  ///
  /// [timeMinutes] 0 selects rooms with unlimited time.
  Future<List<Map<String, dynamic>>> listRooms({
    String? search,
    RoomStatus? status,
    int? timeMinutes,
  }) async {
    final term = search?.trim().toLowerCase() ?? '';
    final rooms = (await roomRepository.findNotClosed()).where((room) {
      if (room.isPrivate || room.passwordHash != null) {
        return false;
      }
      if (term.isNotEmpty &&
          !room.name.toLowerCase().contains(term) &&
          !room.roomCode.toLowerCase().contains(term)) {
        return false;
      }
      if (status != null && room.status != status) {
        return false;
      }
      return timeMinutes == null ||
          room.timeControlSeconds == timeMinutes * 60;
    }).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    final result = <Map<String, dynamic>>[];
    for (final room in rooms) {
      final members = await roomMemberRepository.findByRoomId(room.id);
      result.add({
        ...room.toJson(),
        'playerCount': members.where((m) => m.role.isPlayer).length,
      });
    }
    return result;
  }

  /// MC-35. Takes a player seat in the room with this code.
  Future<RoomSnapshot> joinByCode({
    required String userId,
    required String code,
    String? password,
  }) async {
    final room =
        await roomRepository.findByRoomCode(code.trim().toUpperCase());
    if (room == null) {
      throw const ApiException(
        statusCode: 404,
        code: 'ROOM_NOT_FOUND',
        message: 'Không tìm thấy phòng.',
      );
    }
    return joinRoom(
      roomId: room.id,
      userId: userId,
      password: password,
      playersOnly: true,
    );
  }

  Future<RoomSnapshot> joinRoom({
    required String roomId,
    required String userId,
    RoomMemberRole? preferredRole,
    String? password,
    bool invited = false,
    bool playersOnly = false,
  }) {
    return _userLock.synchronized(userId, () async {
      // Leaving other rooms takes their locks, so it happens before this one.
      final target = await _requireRoom(roomId);
      if (target.status.isSetup &&
          await roomMemberRepository.findByRoomAndUser(roomId, userId) ==
              null) {
        await _leaveFinishedRooms(userId);
      }
      return _roomLock.synchronized(roomId, () async {
        final room = await _requireRoom(roomId);
        if (room.status == RoomStatus.closed) {
          throw ApiException(
            statusCode: 409,
            code: playersOnly ? 'ROOM_CLOSED' : 'ROOM_INVALID_STATUS',
            message: 'Phòng đã đóng.',
          );
        }

        final existing =
            await roomMemberRepository.findByRoomAndUser(roomId, userId);
        if (existing != null) {
          await roomMemberRepository.updateConnectionStatus(
            roomId,
            userId,
            ConnectionStatus.connected,
          );
          return getRoomSnapshot(roomId);
        }

        final otherRoom = await openRoomIdOf(userId);
        if (otherRoom != null && otherRoom != roomId) {
          throw _alreadyInRoom();
        }

        final passwordHash = room.passwordHash;
        if (!invited &&
            passwordHash != null &&
            !passwordService.verifyPassword(password ?? '', passwordHash)) {
          throw const ApiException(
            statusCode: 403,
            code: 'WRONG_PASSWORD',
            message: 'Sai mật khẩu phòng.',
          );
        }

        final currentMembers =
            await roomMemberRepository.findByRoomId(roomId);
        final hasRed = currentMembers.any((m) => m.role == RoomMemberRole.red);
        final hasBlack =
            currentMembers.any((m) => m.role == RoomMemberRole.black);

        if (playersOnly) {
          if (room.status == RoomStatus.playing) {
            throw const ApiException(
              statusCode: 409,
              code: 'ROOM_PLAYING',
              message: 'Phòng đang thi đấu.',
            );
          }
          if (room.status == RoomStatus.finished) {
            throw const ApiException(
              statusCode: 409,
              code: 'ROOM_CLOSED',
              message: 'Ván trong phòng đã kết thúc.',
            );
          }
          if (hasRed && hasBlack) {
            throw const ApiException(
              statusCode: 409,
              code: 'ROOM_FULL',
              message: 'Phòng đã đầy.',
            );
          }
        }

        RoomMemberRole assignedRole;
        if (preferredRole == RoomMemberRole.spectator || !room.status.isSetup) {
          assignedRole = RoomMemberRole.spectator;
        } else if (preferredRole == RoomMemberRole.red && !hasRed) {
          assignedRole = RoomMemberRole.red;
        } else if (preferredRole == RoomMemberRole.black && !hasBlack) {
          assignedRole = RoomMemberRole.black;
        } else if (!hasRed) {
          assignedRole = RoomMemberRole.red;
        } else if (!hasBlack) {
          assignedRole = RoomMemberRole.black;
        } else {
          assignedRole = RoomMemberRole.spectator;
        }

        await roomMemberRepository.upsert(
          RoomMemberModel(
            id: _uuid.v4(),
            roomId: roomId,
            userId: userId,
            role: assignedRole,
            isReady: false,
            connectionStatus: ConnectionStatus.connected,
            joinedAt: _clock(),
          ),
        );

        final cached = roomBoardCache.get(roomId);
        if (cached != null && assignedRole.isPlayer) {
          final side = assignedRole == RoomMemberRole.red
              ? ChessSide.red
              : ChessSide.black;
          await roomBoardCache.atomicUpdate(roomId, (current) {
            final base = current ?? cached;
            final updatedPlayers = Map<ChessSide, PlayerConnectionInfo>.from(
              base.players,
            );
            updatedPlayers[side] = PlayerConnectionInfo(
              userId: userId,
              side: side,
              isConnected: true,
            );
            return base.copyWith(players: updatedPlayers, updatedAt: _clock());
          });
        }

        if (assignedRole.isPlayer) {
          await _refreshSeatStatus(roomId);
          await roomRepository.touch(roomId, _clock());
        }
        return getRoomSnapshot(roomId);
      });
    });
  }

  /// MC-36. A player who is in a running match has to resign first.
  Future<RoomSnapshot> leaveRoom({
    required String roomId,
    required String userId,
  }) {
    return _roomLock.synchronized(roomId, () async {
      final room = await _requireRoom(roomId);
      final member =
          await roomMemberRepository.findByRoomAndUser(roomId, userId);
      if (member != null &&
          !(room.status == RoomStatus.playing && member.role.isPlayer)) {
        await _removeMember(room, member);
      }
      return getRoomSnapshot(roomId);
    });
  }

  /// MC-36. Closes rooms in which one person has been idle too long.
  Future<List<ClosedRoom>> closeIdleRooms({
    Duration idleLimit = const Duration(minutes: 30),
  }) async {
    final closed = <ClosedRoom>[];
    for (final candidate in await roomRepository.findNotClosed()) {
      await _roomLock.synchronized(candidate.id, () async {
        final room = await roomRepository.findById(candidate.id);
        if (room == null ||
            room.status == RoomStatus.playing ||
            room.status == RoomStatus.closed) {
          return;
        }
        final members = await roomMemberRepository.findByRoomId(room.id);
        final lastActivity =
            room.lastActivityAt ?? room.endedAt ?? room.createdAt;
        if (members.length != 1 ||
            _clock().difference(lastActivity) < idleLimit) {
          return;
        }
        final member = members.first;
        await _removeMember(room, member);
        closed.add(ClosedRoom(room.id, member.userId));
      });
    }
    return closed;
  }

  Future<void> _removeMember(RoomModel room, RoomMemberModel member) async {
    await roomMemberRepository.remove(room.id, member.userId);
    final remaining = await roomMemberRepository.findByRoomId(room.id);
    if (remaining.isEmpty) {
      roomBoardCache.evict(room.id);
      await roomRepository.updateStatus(
        room.id,
        RoomStatus.closed,
        endedAt: _clock(),
      );
      return;
    }

    if (room.hostUserId == member.userId) {
      final next = remaining.firstWhere(
        (m) => m.role.isPlayer,
        orElse: () => remaining.first,
      );
      await roomRepository.updateHost(room.id, next.userId);
    }
    if (member.role.isPlayer) {
      // The seat is free again, so the room waits and nobody stays ready.
      roomBoardCache.evict(room.id);
      for (final other in remaining.where((m) => m.role.isPlayer)) {
        await roomMemberRepository.updateReady(room.id, other.userId, false);
      }
      await roomRepository.updateStatus(room.id, RoomStatus.waiting);
    }
    await roomRepository.touch(room.id, _clock());
  }

  Future<void> _leaveFinishedRooms(String userId) async {
    final memberships = await roomMemberRepository.findByUserId(userId);
    for (final membership in memberships) {
      await _roomLock.synchronized(membership.roomId, () async {
        final room = await roomRepository.findById(membership.roomId);
        if (room != null && room.status == RoomStatus.finished) {
          await _removeMember(room, membership);
        }
      });
    }
  }

  Future<void> _refreshSeatStatus(String roomId) async {
    final room = await _requireRoom(roomId);
    if (!room.status.isSetup) {
      return;
    }
    final members = await roomMemberRepository.findByRoomId(roomId);
    final players = members.where((m) => m.role.isPlayer).length;
    final next = players >= 2 ? RoomStatus.full : RoomStatus.waiting;
    if (next != room.status) {
      await roomRepository.updateStatus(roomId, next);
    }
  }

  Future<RoomSnapshot> setMemberReady({
    required String roomId,
    required String userId,
    required bool isReady,
  }) async {
    final room = await _requireRoom(roomId);
    if (!room.status.isSetup) {
      throw const ApiException(
        statusCode: 409,
        code: 'ROOM_INVALID_STATUS',
        message: 'Ready state can only be changed while room is waiting.',
      );
    }

    final member = await roomMemberRepository.findByRoomAndUser(roomId, userId);
    if (member == null || !member.role.isPlayer) {
      throw const ApiException(
        statusCode: 403,
        code: 'FORBIDDEN',
        message: 'Only seated players can change ready status.',
      );
    }

    await roomMemberRepository.updateReady(roomId, userId, isReady);
    await roomRepository.touch(roomId, _clock());
    return getRoomSnapshot(roomId);
  }

  Future<RoomSnapshot> startMatch({
    required String roomId,
    required String requesterId,
  }) async {
    final room = await _requireRoom(roomId);
    if (!room.status.isSetup) {
      throw const ApiException(
        statusCode: 409,
        code: 'ROOM_INVALID_STATUS',
        message: 'Room is not in waiting state.',
      );
    }

    final members = await roomMemberRepository.findByRoomId(roomId);
    RoomMemberModel? redMember;
    RoomMemberModel? blackMember;
    for (final member in members) {
      if (member.role == RoomMemberRole.red) {
        redMember = member;
      } else if (member.role == RoomMemberRole.black) {
        blackMember = member;
      }
    }

    if (redMember == null || blackMember == null) {
      throw const ApiException(
        statusCode: 409,
        code: 'ROOM_PLAYERS_INCOMPLETE',
        message: 'Both Red and Black players must join before starting.',
      );
    }

    if (requesterId != room.hostUserId &&
        requesterId != redMember.userId &&
        requesterId != blackMember.userId) {
      throw const ApiException(
        statusCode: 403,
        code: 'FORBIDDEN',
        message: 'Only room host or players can start the match.',
      );
    }

    if (!redMember.isReady || !blackMember.isReady) {
      throw const ApiException(
        statusCode: 409,
        code: 'PLAYERS_NOT_READY',
        message: 'Both players must be ready before starting the match.',
      );
    }

    final now = _clock();
    final initialTimeMs = room.timeControlSeconds * 1000;
    final incrementMs = room.incrementSeconds * 1000;

    final match = await matchHistoryService.startMatch(
      roomId: room.id,
      redPlayerId: redMember.userId,
      blackPlayerId: blackMember.userId,
      initialTimeMs: initialTimeMs,
    );

    await roomRepository.updateStatus(
      room.id,
      RoomStatus.playing,
      startedAt: now,
    );

    final players = <ChessSide, PlayerConnectionInfo>{
      ChessSide.red: PlayerConnectionInfo(
        userId: redMember.userId,
        side: ChessSide.red,
        isConnected: redMember.connectionStatus == ConnectionStatus.connected,
        disconnectedAt: redMember.disconnectedAt,
      ),
      ChessSide.black: PlayerConnectionInfo(
        userId: blackMember.userId,
        side: ChessSide.black,
        isConnected: blackMember.connectionStatus == ConnectionStatus.connected,
        disconnectedAt: blackMember.disconnectedAt,
      ),
    };

    await roomBoardCache.atomicUpdate(room.id, (_) {
      return RoomGameState.initial(
        roomId: room.id,
        matchId: match.id,
        initialTimeMs: initialTimeMs,
        incrementMs: incrementMs,
        status: RoomStatus.playing.value,
        players: players,
        now: now,
      );
    });

    return getRoomSnapshot(room.id);
  }

  Future<RoomGameState?> finishMatch({
    required String roomId,
    required ChessSide? winnerSide,
    required MatchEndReason endReason,
    int? overrideRedRemainingMs,
    int? overrideBlackRemainingMs,
  }) async {
    final now = _clock();
    RoomGameState? finalizedState;

    await roomBoardCache.runAtomic<void>(roomId, (current) async {
      if (current == null || current.status != RoomStatus.playing.value) {
        return;
      }

      final redMs = overrideRedRemainingMs ??
          current.currentRemainingMs(ChessSide.red, now);
      final blackMs = overrideBlackRemainingMs ??
          current.currentRemainingMs(ChessSide.black, now);

      final updated = current.copyWith(
        status: RoomStatus.finished.value,
        redRemainingMs: redMs,
        blackRemainingMs: blackMs,
        clearLastTurnStartedAt: true,
        winnerSide: winnerSide?.value,
        endReason: endReason.value,
        updatedAt: now,
      );
      roomBoardCache.set(roomId, updated);
      finalizedState = updated;
    });

    if (finalizedState == null) {
      return null;
    }

    await roomRepository.updateStatus(
      roomId,
      RoomStatus.finished,
      endedAt: now,
      winnerSide: winnerSide?.value,
      endReason: endReason.value,
    );
    await roomRepository.touch(roomId, now);

    final matchId = finalizedState!.matchId;
    if (matchId != null) {
      await matchHistoryService.finalizeMatch(
        matchId: matchId,
        winnerSide: winnerSide,
        endReason: endReason,
        moveCount: finalizedState!.moveCount,
      );
    }

    return finalizedState;
  }

  Future<RoomModel> _requireRoom(String roomId) async {
    final room = await roomRepository.findById(roomId);
    if (room == null) {
      throw const ApiException(
        statusCode: 404,
        code: 'ROOM_NOT_FOUND',
        message: 'Room does not exist.',
      );
    }
    return room;
  }

  static ApiException _alreadyInRoom() => const ApiException(
        statusCode: 409,
        code: 'ALREADY_IN_ROOM',
        message: 'Bạn đang ở một phòng khác.',
      );
}
