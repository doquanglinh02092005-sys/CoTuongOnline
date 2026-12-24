import 'package:uuid/uuid.dart';

import '../cache/room_board_cache.dart';
import '../cache/room_game_state.dart';
import '../models/api_error.dart';
import '../models/chess_models.dart';
import '../models/match_history_model.dart';
import '../models/room_member_model.dart';
import '../models/room_model.dart';
import '../repositories/interfaces.dart';
import 'match_history_service.dart';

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

class RoomService {
  final RoomRepository roomRepository;
  final RoomMemberRepository roomMemberRepository;
  final RoomBoardCache roomBoardCache;
  final MatchHistoryService matchHistoryService;
  final Uuid _uuid;
  final DateTime Function() _clock;

  RoomService({
    required this.roomRepository,
    required this.roomMemberRepository,
    required this.roomBoardCache,
    required this.matchHistoryService,
    Uuid? uuid,
    DateTime Function()? clock,
  })  : _uuid = uuid ?? const Uuid(),
        _clock = clock ?? (() => DateTime.now().toUtc());

  Future<RoomSnapshot> getRoomSnapshot(String roomId) async {
    final room = await _requireRoom(roomId);
    final members = await roomMemberRepository.findByRoomId(roomId);
    final gameState = roomBoardCache.get(roomId);
    return RoomSnapshot(room: room, members: members, gameState: gameState);
  }

  Future<RoomSnapshot> joinRoom({
    required String roomId,
    required String userId,
    RoomMemberRole? preferredRole,
  }) async {
    final room = await _requireRoom(roomId);
    if (room.status == RoomStatus.closed) {
      throw const ApiException(
        statusCode: 409,
        code: 'ROOM_INVALID_STATUS',
        message: 'Cannot join a closed room.',
      );
    }

    final existing = await roomMemberRepository.findByRoomAndUser(roomId, userId);
    if (existing != null) {
      await roomMemberRepository.updateConnectionStatus(
        roomId,
        userId,
        ConnectionStatus.connected,
      );
      return getRoomSnapshot(roomId);
    }

    final currentMembers = await roomMemberRepository.findByRoomId(roomId);
    final hasRed = currentMembers.any((m) => m.role == RoomMemberRole.red);
    final hasBlack = currentMembers.any((m) => m.role == RoomMemberRole.black);

    RoomMemberRole assignedRole;
    if (preferredRole == RoomMemberRole.spectator ||
        room.status != RoomStatus.waiting) {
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
      final side =
          assignedRole == RoomMemberRole.red ? ChessSide.red : ChessSide.black;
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

    return getRoomSnapshot(roomId);
  }

  Future<RoomSnapshot> leaveRoom({
    required String roomId,
    required String userId,
  }) async {
    final room = await _requireRoom(roomId);
    final member = await roomMemberRepository.findByRoomAndUser(roomId, userId);
    if (member != null &&
        !(room.status == RoomStatus.playing && member.role.isPlayer)) {
      await roomMemberRepository.remove(roomId, userId);
    }
    return getRoomSnapshot(roomId);
  }

  Future<RoomSnapshot> setMemberReady({
    required String roomId,
    required String userId,
    required bool isReady,
  }) async {
    final room = await _requireRoom(roomId);
    if (room.status != RoomStatus.waiting) {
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
    return getRoomSnapshot(roomId);
  }

  Future<RoomSnapshot> startMatch({
    required String roomId,
    required String requesterId,
  }) async {
    final room = await _requireRoom(roomId);
    if (room.status != RoomStatus.waiting) {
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

    final matchId = finalizedState!.matchId;
    if (matchId != null) {
      await matchHistoryService.finalizeMatch(
        matchId: matchId,
        winnerSide: winnerSide,
        endReason: endReason,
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
}
