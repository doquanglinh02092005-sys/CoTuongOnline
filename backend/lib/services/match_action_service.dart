import 'dart:async';

import '../cache/room_board_cache.dart';
import '../cache/room_game_state.dart';
import '../engine/xiangqi_board.dart';
import '../hubs/realtime_hub.dart';
import '../models/api_error.dart';
import '../models/chess_models.dart';
import '../models/match_history_model.dart';
import '../models/room_member_model.dart';
import '../models/room_model.dart';
import '../models/saved_game_model.dart';
import '../repositories/interfaces.dart';
import 'match_history_service.dart';

/// Something one player asked and the other has not answered yet.
class _PendingRequest {
  final String matchId;
  final String fromUserId;
  final String toUserId;
  final Timer timer;

  _PendingRequest({
    required this.matchId,
    required this.fromUserId,
    required this.toUserId,
    required this.timer,
  });
}

/// Resign, draw offers, save and load (MC-81 to MC-84).
class MatchActionService {
  /// MC-72: a player may offer again after making this many more moves.
  static const int movesBetweenDrawOffers = 5;

  final RealtimeHub hub;
  final RoomBoardCache roomBoardCache;
  final RoomRepository roomRepository;
  final RoomMemberRepository roomMemberRepository;
  final SavedGameRepository savedGameRepository;
  final UserRepository userRepository;
  final MatchHistoryService matchHistoryService;
  final Duration requestTimeout;
  final int maxPausedPerPlayer;
  final DateTime Function() _clock;

  final Map<String, _PendingRequest> _drawOffers = {};
  final Map<String, _PendingRequest> _saveRequests = {};
  final Map<String, _PendingRequest> _loadRequests = {};

  /// Moves the player had made when last offering, by match and user.
  final Map<String, int> _movesAtLastOffer = {};

  MatchActionService({
    required this.hub,
    required this.roomBoardCache,
    required this.roomRepository,
    required this.roomMemberRepository,
    required this.savedGameRepository,
    required this.userRepository,
    required this.matchHistoryService,
    this.requestTimeout = const Duration(seconds: 30),
    this.maxPausedPerPlayer = 10,
    DateTime Function()? clock,
  }) : _clock = clock ?? (() => DateTime.now().toUtc()) {
    hub.registerEvent('game:resign', (userId, data) {
      return resign(userId: userId, roomId: _roomIdOf(data));
    });
    hub.registerEvent('game:draw_offer', (userId, data) {
      return offerDraw(userId: userId, roomId: _roomIdOf(data));
    });
    hub.registerEvent('game:draw_respond', (userId, data) {
      return respondDraw(
        userId: userId,
        roomId: _roomIdOf(data),
        accept: data['accept'] == true,
      );
    });
    hub.registerEvent('game:save_request', (userId, data) {
      return requestSave(userId: userId, roomId: _roomIdOf(data));
    });
    hub.registerEvent('game:save_respond', (userId, data) {
      return respondSave(
        userId: userId,
        roomId: _roomIdOf(data),
        accept: data['accept'] == true,
      );
    });
    hub.registerEvent('game:load_request', (userId, data) {
      final savedGameId = data['savedGameId'];
      return requestLoad(
        userId: userId,
        roomId: _roomIdOf(data),
        savedGameId: savedGameId is String ? savedGameId : '',
      );
    });
    hub.registerEvent('game:load_respond', (userId, data) {
      return respondLoad(
        userId: userId,
        roomId: _roomIdOf(data),
        accept: data['accept'] == true,
      );
    });
    hub.matchStoppedListeners.add(_onMatchStopped);
    hub.moveListeners.add(_onMove);
  }

  Future<void> resign({required String userId, required String roomId}) async {
    final (_, side) = _requirePlayer(userId, roomId);
    final ended = await hub.endMatch(
      roomId,
      winnerSide: side.opposite,
      endReason: MatchEndReason.resign,
    );
    if (!ended) {
      throw _notPlaying();
    }
  }

  Future<DateTime> offerDraw({
    required String userId,
    required String roomId,
  }) async {
    final (state, side) = _requirePlayer(userId, roomId);
    final matchId = state.matchId!;
    if (_drawOffers.containsKey(roomId)) {
      throw const ApiException(
        statusCode: 409,
        code: 'DRAW_OFFER_PENDING',
        message: 'Đang chờ trả lời một đề nghị hòa.',
      );
    }

    final movesMade = _movesMadeBy(side, state.moveCount);
    final key = '$matchId:$userId';
    final lastOffer = _movesAtLastOffer[key];
    if (lastOffer != null && movesMade - lastOffer < movesBetweenDrawOffers) {
      final remaining = movesBetweenDrawOffers - (movesMade - lastOffer);
      throw ApiException(
        statusCode: 409,
        code: 'DRAW_OFFER_TOO_SOON',
        message: 'Đi thêm $remaining nước nữa mới được đề nghị hòa lại.',
      );
    }
    _movesAtLastOffer[key] = movesMade;

    final opponentId = state.players[side.opposite]!.userId;
    final expiresAt = _clock().add(requestTimeout);
    _drawOffers[roomId] = _PendingRequest(
      matchId: matchId,
      fromUserId: userId,
      toUserId: opponentId,
      timer: Timer(requestTimeout, () => _declineDraw(roomId, 'expired')),
    );
    hub.notifyUsers([userId, opponentId], 'game:draw_offered', {
      'roomId': roomId,
      'fromUserId': userId,
      'fromSide': side.value,
      'expiresAt': expiresAt.toIso8601String(),
    });
    return expiresAt;
  }

  Future<void> respondDraw({
    required String userId,
    required String roomId,
    required bool accept,
  }) async {
    final (state, _) = _requirePlayer(userId, roomId);
    final offer = _drawOffers[roomId];
    if (offer == null ||
        offer.toUserId != userId ||
        offer.matchId != state.matchId) {
      throw const ApiException(
        statusCode: 409,
        code: 'NO_DRAW_OFFER',
        message: 'Không có đề nghị hòa nào đang chờ bạn.',
      );
    }
    if (!accept) {
      _declineDraw(roomId, 'rejected');
      return;
    }
    _cancel(_drawOffers, roomId);
    final ended = await hub.endMatch(
      roomId,
      winnerSide: null,
      endReason: MatchEndReason.agreedDraw,
    );
    if (!ended) {
      throw _notPlaying();
    }
  }

  /// MC-83. Asks the opponent to pause and save the running match.
  Future<void> requestSave({
    required String userId,
    required String roomId,
  }) async {
    final (state, side) = _requirePlayer(userId, roomId);
    final opponentId = state.players[side.opposite]!.userId;
    for (final playerId in [userId, opponentId]) {
      await _checkSaveLimit(playerId, state.matchId!);
    }
    _cancel(_saveRequests, roomId);
    _saveRequests[roomId] = _PendingRequest(
      matchId: state.matchId!,
      fromUserId: userId,
      toUserId: opponentId,
      timer: Timer(requestTimeout, () {
        _declineRequest(_saveRequests, roomId, 'game:save_declined', 'expired');
      }),
    );
    hub.notifyUsers([opponentId], 'game:save_requested', {
      'roomId': roomId,
      'fromUserId': userId,
      'expiresAt': _clock().add(requestTimeout).toIso8601String(),
    });
  }

  Future<SavedGameModel?> respondSave({
    required String userId,
    required String roomId,
    required bool accept,
  }) async {
    final request = _saveRequests[roomId];
    if (request == null || request.toUserId != userId) {
      throw const ApiException(
        statusCode: 409,
        code: 'NO_SAVE_REQUEST',
        message: 'Không có yêu cầu lưu ván nào đang chờ bạn.',
      );
    }
    if (!accept) {
      _declineRequest(
        _saveRequests,
        roomId,
        'game:save_declined',
        'rejected',
      );
      return null;
    }
    _cancel(_saveRequests, roomId);
    return _pauseAndSave(roomId, request.matchId);
  }

  Future<SavedGameModel> _pauseAndSave(String roomId, String matchId) async {
    SavedGameModel? saved;
    RoomGameState? paused;
    await roomBoardCache.runAtomic<void>(roomId, (current) async {
      if (current == null ||
          current.status != RoomStatus.playing.value ||
          current.matchId != matchId) {
        return;
      }
      final now = _clock();
      final room = await roomRepository.findById(roomId);
      final game = SavedGameModel(
        matchId: matchId,
        roomId: roomId,
        redPlayerId: current.players[ChessSide.red]!.userId,
        blackPlayerId: current.players[ChessSide.black]!.userId,
        status: SavedGameStatus.paused,
        pieces: current.board.pieces,
        activeTurn: current.activeTurn,
        moveCount: current.moveCount,
        redRemainingMs: current.currentRemainingMs(ChessSide.red, now),
        blackRemainingMs: current.currentRemainingMs(ChessSide.black, now),
        initialTimeMs: (room?.timeControlSeconds ?? 0) * 1000,
        incrementMs: current.incrementMs,
        positions: current.positions,
        savedAt: now,
      );
      await savedGameRepository.upsert(game);
      hub.clockManager.stopRoomClock(roomId);
      hub.clockManager.cancelAllGraceTimersForRoom(roomId);
      roomBoardCache.evict(roomId);
      saved = game;
      paused = current;
    });

    final game = saved;
    if (game == null) {
      throw _notPlaying();
    }
    await roomRepository.updateStatus(roomId, RoomStatus.full);
    await roomRepository.touch(roomId, _clock());
    for (final playerId in [game.redPlayerId, game.blackPlayerId]) {
      await roomMemberRepository.updateReady(roomId, playerId, false);
    }
    await hub.notifyMatchStopped(paused!.copyWith(status: 'paused'));
    hub.notifyUsers(
      [game.redPlayerId, game.blackPlayerId],
      'game:paused',
      {'roomId': roomId, 'savedGame': game.toJson()},
    );
    hub.publishRoom(await hub.roomService.getRoomSnapshot(roomId));
    return game;
  }

  /// MC-83. Asks the other original player to continue a paused match here.
  Future<void> requestLoad({
    required String userId,
    required String roomId,
    required String savedGameId,
  }) async {
    final game = await _requireLoadable(userId, roomId, savedGameId);
    final opponentId =
        userId == game.redPlayerId ? game.blackPlayerId : game.redPlayerId;
    _cancel(_loadRequests, roomId);
    _loadRequests[roomId] = _PendingRequest(
      matchId: game.matchId,
      fromUserId: userId,
      toUserId: opponentId,
      timer: Timer(requestTimeout, () {
        _declineRequest(_loadRequests, roomId, 'game:load_declined', 'expired');
      }),
    );
    hub.notifyUsers([opponentId], 'game:load_requested', {
      'roomId': roomId,
      'fromUserId': userId,
      'savedGame': game.toJson(),
      'expiresAt': _clock().add(requestTimeout).toIso8601String(),
    });
  }

  Future<void> respondLoad({
    required String userId,
    required String roomId,
    required bool accept,
  }) async {
    final request = _loadRequests[roomId];
    if (request == null || request.toUserId != userId) {
      throw const ApiException(
        statusCode: 409,
        code: 'NO_LOAD_REQUEST',
        message: 'Không có yêu cầu tải ván nào đang chờ bạn.',
      );
    }
    if (!accept) {
      _declineRequest(
        _loadRequests,
        roomId,
        'game:load_declined',
        'rejected',
      );
      return;
    }
    _cancel(_loadRequests, roomId);
    await _resume(userId, roomId, request.matchId);
  }

  Future<SavedGameModel> _requireLoadable(
    String userId,
    String roomId,
    String savedGameId,
  ) async {
    final game = await requireVisible(userId, savedGameId);
    if (game.status != SavedGameStatus.paused) {
      throw const ApiException(
        statusCode: 409,
        code: 'GAME_ALREADY_FINISHED',
        message: 'Ván đã có kết quả, chỉ xem lại được.',
      );
    }
    final room = await roomRepository.findById(roomId);
    if (room == null || room.status == RoomStatus.closed) {
      throw const ApiException(
        statusCode: 404,
        code: 'ROOM_NOT_FOUND',
        message: 'Không tìm thấy phòng.',
      );
    }
    if (room.status == RoomStatus.playing) {
      throw const ApiException(
        statusCode: 409,
        code: 'ROOM_PLAYING',
        message: 'Phòng đang thi đấu.',
      );
    }
    final members = await roomMemberRepository.findByRoomId(roomId);
    for (final playerId in [game.redPlayerId, game.blackPlayerId]) {
      final isPlayerHere =
          members.any((m) => m.userId == playerId && m.role.isPlayer);
      if (!isPlayerHere || !hub.isUserConnected(playerId)) {
        throw const ApiException(
          statusCode: 409,
          code: 'PLAYER_MISSING',
          message: 'Cần đủ hai người chơi cũ trong phòng và đang trực tuyến.',
        );
      }
    }
    return game;
  }

  Future<void> _resume(String userId, String roomId, String matchId) async {
    final game = await _requireLoadable(userId, roomId, matchId);
    final members = await roomMemberRepository.findByRoomId(roomId);
    for (final member in members) {
      final isRed = member.userId == game.redPlayerId;
      if (isRed || member.userId == game.blackPlayerId) {
        await roomMemberRepository.upsert(
          RoomMemberModel(
            id: member.id,
            roomId: roomId,
            userId: member.userId,
            role: isRed ? RoomMemberRole.red : RoomMemberRole.black,
            connectionStatus: ConnectionStatus.connected,
            joinedAt: member.joinedAt,
          ),
        );
      }
    }

    final now = _clock();
    await roomBoardCache.atomicUpdate(roomId, (_) {
      return RoomGameState(
        roomId: roomId,
        matchId: game.matchId,
        board: XiangqiBoard.fromPieces(game.pieces),
        activeTurn: game.activeTurn,
        moveCount: game.moveCount,
        redRemainingMs: game.redRemainingMs,
        blackRemainingMs: game.blackRemainingMs,
        incrementMs: game.incrementMs,
        untimed: game.initialTimeMs <= 0,
        positions: game.positions,
        lastTurnStartedAt: now,
        status: RoomStatus.playing.value,
        players: {
          ChessSide.red: PlayerConnectionInfo(
            userId: game.redPlayerId,
            side: ChessSide.red,
          ),
          ChessSide.black: PlayerConnectionInfo(
            userId: game.blackPlayerId,
            side: ChessSide.black,
          ),
        },
        updatedAt: now,
      );
    });
    await roomRepository.updateStatus(
      roomId,
      RoomStatus.playing,
      startedAt: now,
    );
    await savedGameRepository.delete(game.matchId);

    final players = [game.redPlayerId, game.blackPlayerId];
    hub.subscribeUsers(roomId, players);
    hub.clockManager.startRoomClock(roomId);
    hub.publishRoom(await hub.roomService.getRoomSnapshot(roomId));
    hub.notifyUsers(players, 'game:loaded', {
      'roomId': roomId,
      'matchId': game.matchId,
    });
  }

  /// MC-83. The caller's own games, newest first.
  Future<List<Map<String, dynamic>>> listGames(
    String userId, {
    SavedGameStatus? status,
  }) async {
    final games = (await savedGameRepository.findByPlayer(userId))
        .where(
          (game) =>
              game.isVisibleTo(userId) &&
              (status == null || game.status == status),
        )
        .toList()
      ..sort((a, b) => b.savedAt.compareTo(a.savedAt));
    final names = <String, String?>{};
    final result = <Map<String, dynamic>>[];
    for (final game in games) {
      for (final id in [game.redPlayerId, game.blackPlayerId]) {
        if (!names.containsKey(id)) {
          names[id] = (await userRepository.findById(id))?.username;
        }
      }
      result.add({
        ...game.toJson(),
        'redName': names[game.redPlayerId],
        'blackName': names[game.blackPlayerId],
      });
    }
    return result;
  }

  /// MC-83. One stored game with its moves, for replaying it.
  Future<Map<String, dynamic>> gameDetail(
    String userId,
    String savedGameId,
  ) async {
    final game = await requireVisible(userId, savedGameId);
    final moves = await matchHistoryService.getMovesByMatchId(game.matchId);
    return {
      ...game.toJson(),
      'board': XiangqiBoard.fromPieces(game.pieces).toSnapshotJson(),
      'moves': moves.map((move) => move.toJson()).toList(),
    };
  }

  /// MC-84. Removes the game from the caller's list only.
  Future<void> deleteGame(String userId, String savedGameId) async {
    final game = await requireVisible(userId, savedGameId);
    await savedGameRepository.upsert(game.hideFor(userId));
  }

  /// MC-84. A missing game and somebody else's game look the same.
  Future<SavedGameModel> requireVisible(
    String userId,
    String savedGameId,
  ) async {
    final game = await savedGameRepository.findByMatchId(savedGameId);
    if (game == null || !game.isVisibleTo(userId)) {
      throw const ApiException(
        statusCode: 404,
        code: 'SAVED_GAME_NOT_FOUND',
        message: 'Không tìm thấy ván đã lưu.',
      );
    }
    return game;
  }

  Future<void> _checkSaveLimit(String userId, String matchId) async {
    final paused = (await savedGameRepository.findByPlayer(userId)).where(
      (game) =>
          game.matchId != matchId &&
          game.status == SavedGameStatus.paused &&
          game.isVisibleTo(userId),
    );
    if (paused.length >= maxPausedPerPlayer) {
      throw ApiException(
        statusCode: 409,
        code: 'SAVE_LIMIT_REACHED',
        message: 'Mỗi người chỉ giữ tối đa $maxPausedPerPlayer ván tạm dừng.',
      );
    }
  }

  /// Keeps finished matches so they can be replayed.
  Future<void> _onMatchStopped(RoomGameState state) async {
    _cancel(_drawOffers, state.roomId);
    _cancel(_saveRequests, state.roomId);
    final matchId = state.matchId;
    final red = state.players[ChessSide.red];
    final black = state.players[ChessSide.black];
    if (state.status != RoomStatus.finished.value ||
        matchId == null ||
        red == null ||
        black == null) {
      return;
    }
    final room = await roomRepository.findById(state.roomId);
    await savedGameRepository.upsert(
      SavedGameModel(
        matchId: matchId,
        roomId: state.roomId,
        redPlayerId: red.userId,
        blackPlayerId: black.userId,
        status: SavedGameStatus.finished,
        pieces: state.board.pieces,
        activeTurn: state.activeTurn,
        moveCount: state.moveCount,
        redRemainingMs: state.redRemainingMs,
        blackRemainingMs: state.blackRemainingMs,
        initialTimeMs: (room?.timeControlSeconds ?? 0) * 1000,
        incrementMs: state.incrementMs,
        positions: state.positions,
        winnerSide: state.winnerSide,
        endReason: state.endReason,
        savedAt: _clock(),
      ),
    );
  }

  /// MC-72: a move by the opponent turns the offer down.
  void _onMove(String roomId, ChessSide mover) {
    final offer = _drawOffers[roomId];
    if (offer == null) {
      return;
    }
    final state = roomBoardCache.get(roomId);
    if (state != null && state.players[mover]?.userId == offer.toUserId) {
      _declineDraw(roomId, 'opponent_moved');
    }
  }

  void _declineDraw(String roomId, String reason) {
    _declineRequest(_drawOffers, roomId, 'game:draw_declined', reason);
  }

  void _declineRequest(
    Map<String, _PendingRequest> requests,
    String roomId,
    String event,
    String reason,
  ) {
    final request = _cancel(requests, roomId);
    if (request != null) {
      hub.notifyUsers([request.fromUserId, request.toUserId], event, {
        'roomId': roomId,
        'reason': reason,
      });
    }
  }

  _PendingRequest? _cancel(
    Map<String, _PendingRequest> requests,
    String roomId,
  ) {
    final request = requests.remove(roomId);
    request?.timer.cancel();
    return request;
  }

  (RoomGameState, ChessSide) _requirePlayer(String userId, String roomId) {
    final state = roomBoardCache.get(roomId);
    if (state == null ||
        state.status != RoomStatus.playing.value ||
        state.matchId == null) {
      throw _notPlaying();
    }
    final side = state.sideForUser(userId);
    if (side == null) {
      throw const ApiException(
        statusCode: 403,
        code: 'NOT_A_PLAYER',
        message: 'Chỉ người chơi của ván mới dùng được chức năng này.',
      );
    }
    return (state, side);
  }

  static int _movesMadeBy(ChessSide side, int moveCount) =>
      side == ChessSide.red ? (moveCount + 1) ~/ 2 : moveCount ~/ 2;

  static String _roomIdOf(Map<String, dynamic> data) {
    final roomId = data['roomId'];
    if (roomId is! String || roomId.isEmpty) {
      throw const ApiException(
        statusCode: 400,
        code: 'VALIDATION_ERROR',
        message: 'roomId is required.',
      );
    }
    return roomId;
  }

  static ApiException _notPlaying() => const ApiException(
        statusCode: 409,
        code: 'GAME_NOT_ACTIVE',
        message: 'Phòng không có ván đang đấu.',
      );
}
