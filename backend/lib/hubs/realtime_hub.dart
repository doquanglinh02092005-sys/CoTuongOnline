import 'dart:async';
import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:shelf_web_socket/shelf_web_socket.dart';
import 'package:uuid/uuid.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../cache/room_board_cache.dart';
import '../cache/room_game_state.dart';
import '../engine/check_evaluator.dart';
import '../engine/move_validator.dart';
import '../models/api_error.dart';
import '../models/chess_models.dart';
import '../models/match_history_model.dart';
import '../models/room_invitation_model.dart';
import '../models/room_member_model.dart';
import '../models/room_model.dart';
import '../repositories/interfaces.dart';
import '../services/clock_manager.dart';
import '../services/invitation_service.dart';
import '../services/jwt_service.dart';
import '../services/match_history_service.dart';
import '../services/room_service.dart';
import '../middlewares/auth_middleware.dart';
import 'hub_connection.dart';

class RealtimeHub implements InvitationRealtimeNotifier {
  final JwtService jwtService;
  final RoomService roomService;
  final RoomBoardCache roomBoardCache;
  final RoomMemberRepository roomMemberRepository;
  final MoveValidator moveValidator;
  final CheckEvaluator checkEvaluator;
  final MatchHistoryService matchHistoryService;
  final ClockManager clockManager;
  final Uuid _uuid;
  final DateTime Function() _clock;

  final Map<String, Set<HubConnection>> _userConnections = {};
  final Map<String, Set<HubConnection>> _roomConnections = {};

  RealtimeHub({
    required this.jwtService,
    required this.roomService,
    required this.roomBoardCache,
    required this.roomMemberRepository,
    required this.moveValidator,
    required this.checkEvaluator,
    required this.matchHistoryService,
    required this.clockManager,
    Uuid? uuid,
    DateTime Function()? clock,
  })  : _uuid = uuid ?? const Uuid(),
        _clock = clock ?? (() => DateTime.now().toUtc()) {
    clockManager.onClockSync = _handleClockSync;
    clockManager.onTimeout = _handleClockTimeout;
    clockManager.onReconnectGraceExpired = _handleReconnectGraceExpired;
  }

  Handler get shelfHandler {
    return (Request request) {
      final token = extractWebSocketToken(request);
      if (token == null || token.isEmpty) {
        throw const ApiException(
          statusCode: 401,
          code: 'UNAUTHORIZED',
          message: 'Missing authentication token for WebSocket connection.',
        );
      }
      final authUser = jwtService.verifyAccessToken(token);
      final upgrade = webSocketHandler((WebSocketChannel channel, String? _) {
        attachConnection(authUser, channel);
      });
      return upgrade(request);
    };
  }

  HubConnection attachConnection(
    AuthenticatedUser authUser,
    WebSocketChannel channel,
  ) {
    final connection = HubConnection(
      id: _uuid.v4(),
      user: authUser,
      channel: channel,
    );

    _userConnections
        .putIfAbsent(authUser.userId, () => <HubConnection>{})
        .add(connection);

    connection.sendEvent('hub:connected', {
      'connectionId': connection.id,
      'userId': authUser.userId,
      'username': authUser.username,
    });

    unawaited(_autoRestoreDisconnectedMatches(connection));

    channel.stream.listen(
      (rawMessage) {
        unawaited(_handleRawMessage(connection, rawMessage));
      },
      onDone: () {
        unawaited(_handleDisconnect(connection));
      },
      onError: (_) {
        unawaited(_handleDisconnect(connection));
      },
      cancelOnError: false,
    );

    return connection;
  }

  @override
  void notifyInvitationReceived({
    required RoomInvitationModel invitation,
    required RoomModel room,
  }) {
    sendToUser(invitation.receiverId, 'invitation:received', {
      'invitation': invitation.toJson(),
      'room': room.toJson(),
    });
  }

  @override
  void notifyInvitationResponded({
    required RoomInvitationModel invitation,
    required bool accepted,
    RoomSnapshot? updatedRoomSnapshot,
  }) {
    final eventName = accepted ? 'invitation:accepted' : 'invitation:rejected';
    sendToUser(invitation.senderId, eventName, {
      'invitation': invitation.toJson(),
    });

    if (accepted && updatedRoomSnapshot != null) {
      broadcastToRoom(invitation.roomId, 'room:members_updated', {
        'roomId': invitation.roomId,
        'members': updatedRoomSnapshot.members.map((m) => m.toJson()).toList(),
      });
      broadcastToRoom(
        invitation.roomId,
        'room:state_sync',
        updatedRoomSnapshot.toJson(now: _clock()),
      );
    }
  }

  void sendToUser(
    String userId,
    String event,
    Map<String, dynamic> data,
  ) {
    final connections = _userConnections[userId];
    if (connections == null) {
      return;
    }
    for (final connection in List<HubConnection>.of(connections)) {
      connection.sendEvent(event, data);
    }
  }

  void broadcastToRoom(
    String roomId,
    String event,
    Map<String, dynamic> data,
  ) {
    final connections = _roomConnections[roomId];
    if (connections == null) {
      return;
    }
    for (final connection in List<HubConnection>.of(connections)) {
      connection.sendEvent(event, data);
    }
  }

  Future<void> _handleRawMessage(
    HubConnection connection,
    Object? rawMessage,
  ) async {
    if (rawMessage is! String) {
      connection.sendEvent('hub:error', {
        'code': 'INVALID_PAYLOAD',
        'message': 'WebSocket messages must be JSON text frames.',
      });
      return;
    }

    Map<String, dynamic> envelope;
    try {
      final decoded = jsonDecode(rawMessage);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Envelope must be a JSON object.');
      }
      envelope = decoded;
    } catch (_) {
      connection.sendEvent('hub:error', {
        'code': 'INVALID_JSON',
        'message': 'Malformed JSON message.',
      });
      return;
    }

    final event = envelope['event'] as String?;
    final dataRaw = envelope['data'];
    final data = dataRaw is Map<String, dynamic>
        ? dataRaw
        : (dataRaw is Map
            ? dataRaw.map((key, value) => MapEntry(key.toString(), value))
            : <String, dynamic>{});

    if (event == null || event.isEmpty) {
      connection.sendEvent('hub:error', {
        'code': 'MISSING_EVENT',
        'message': 'Message must include an "event" field.',
      });
      return;
    }

    try {
      switch (event) {
        case 'room:join':
          await _onRoomJoin(connection, data);
        case 'room:leave':
          await _onRoomLeave(connection, data);
        case 'room:ready':
          await _onRoomReady(connection, data);
        case 'room:start':
          await _onRoomStart(connection, data);
        case 'room:reconnect':
          await _onRoomReconnect(connection, data);
        case 'game:make_move':
          await _onMakeMove(connection, data);
        default:
          connection.sendEvent('hub:error', {
            'code': 'UNKNOWN_EVENT',
            'message': 'Unsupported event "$event".',
          });
      }
    } on ApiException catch (error) {
      connection.sendEvent('hub:error', {
        'event': event,
        'code': error.code,
        'message': error.message,
      });
    } catch (_) {
      connection.sendEvent('hub:error', {
        'event': event,
        'code': 'INTERNAL_ERROR',
        'message': 'Failed to process WebSocket event.',
      });
    }
  }

  Future<void> _onRoomJoin(
    HubConnection connection,
    Map<String, dynamic> data,
  ) async {
    final roomId = _requireString(data, 'roomId');
    final roleRaw = data['role'] as String?;
    final preferredRole =
        roleRaw == null ? null : RoomMemberRole.fromValue(roleRaw);

    final cached = roomBoardCache.get(roomId);
    final isDisconnectedPlayer = cached != null &&
        cached.status == RoomStatus.playing.value &&
        cached.sideForUser(connection.user.userId) != null &&
        !(cached.players[cached.sideForUser(connection.user.userId)!]
                ?.isConnected ??
            true);

    if (isDisconnectedPlayer) {
      await _restorePlayerConnection(connection, roomId);
      return;
    }

    final snapshot = await roomService.joinRoom(
      roomId: roomId,
      userId: connection.user.userId,
      preferredRole: preferredRole,
    );

    _subscribeConnectionToRoom(connection, roomId);
    _broadcastRoomUpdates(roomId, snapshot);
  }

  Future<void> _onRoomLeave(
    HubConnection connection,
    Map<String, dynamic> data,
  ) async {
    final roomId = _requireString(data, 'roomId');
    _unsubscribeConnectionFromRoom(connection, roomId);

    final cached = roomBoardCache.get(roomId);
    final playerSide = cached?.sideForUser(connection.user.userId);
    if (cached != null &&
        cached.status == RoomStatus.playing.value &&
        playerSide != null) {
      if (!_userHasActiveConnectionInRoom(connection.user.userId, roomId)) {
        await _markPlayerDisconnected(roomId, connection.user.userId, playerSide);
      }
      return;
    }

    final snapshot = await roomService.leaveRoom(
      roomId: roomId,
      userId: connection.user.userId,
    );
    _broadcastRoomUpdates(roomId, snapshot);
  }

  Future<void> _onRoomReady(
    HubConnection connection,
    Map<String, dynamic> data,
  ) async {
    final roomId = _requireString(data, 'roomId');
    final isReady = data['isReady'] as bool? ?? true;

    final snapshot = await roomService.setMemberReady(
      roomId: roomId,
      userId: connection.user.userId,
      isReady: isReady,
    );
    _broadcastRoomUpdates(roomId, snapshot);
  }

  Future<void> _onRoomStart(
    HubConnection connection,
    Map<String, dynamic> data,
  ) async {
    final roomId = _requireString(data, 'roomId');
    _subscribeConnectionToRoom(connection, roomId);
    final snapshot = await roomService.startMatch(
      roomId: roomId,
      requesterId: connection.user.userId,
    );

    clockManager.startRoomClock(roomId);
    _broadcastRoomUpdates(roomId, snapshot);
  }

  Future<void> _onRoomReconnect(
    HubConnection connection,
    Map<String, dynamic> data,
  ) async {
    final roomId = _requireString(data, 'roomId');
    await _restorePlayerConnection(connection, roomId);
  }

  Future<void> _onMakeMove(
    HubConnection connection,
    Map<String, dynamic> data,
  ) async {
    final roomId = _requireString(data, 'roomId');
    final fromRow = _parseInt(data['fromRow']);
    final fromCol = _parseInt(data['fromCol']);
    final toRow = _parseInt(data['toRow']);
    final toCol = _parseInt(data['toCol']);

    if (fromRow == null ||
        fromCol == null ||
        toRow == null ||
        toCol == null) {
      connection.sendEvent('game:move_rejected', {
        'roomId': roomId,
        'reasonCode': 'VALIDATION_ERROR',
        'message': 'fromRow, fromCol, toRow, and toCol must be integers.',
      });
      return;
    }

    final move = ChessMove(
      fromRow: fromRow,
      fromCol: fromCol,
      toRow: toRow,
      toCol: toCol,
    );

    Map<String, dynamic>? moveBroadcastPayload;
    Map<String, dynamic>? gameEndedPayload;
    Map<String, dynamic>? rejectionPayload;
    ChessSide? timedOutSide;

    await roomBoardCache.runAtomic<void>(roomId, (current) async {
      if (current == null || current.status != RoomStatus.playing.value) {
        rejectionPayload = {
          'roomId': roomId,
          'reasonCode': 'GAME_NOT_ACTIVE',
          'message': 'No active match is running in this room.',
        };
        return;
      }

      final playerSide = current.sideForUser(connection.user.userId);
      if (playerSide == null) {
        rejectionPayload = {
          'roomId': roomId,
          'reasonCode': 'NOT_A_PLAYER',
          'message': 'You are not a seated player in this match.',
        };
        return;
      }

      if (playerSide != current.activeTurn) {
        rejectionPayload = {
          'roomId': roomId,
          'reasonCode': 'NOT_YOUR_TURN',
          'message': 'It is not your turn to move.',
        };
        return;
      }

      final now = _clock();
      final clockCalc = clockManager.computeAfterMove(current, now);
      if (clockCalc.timedOut) {
        timedOutSide = current.activeTurn;
        rejectionPayload = {
          'roomId': roomId,
          'reasonCode': 'CLOCK_EXPIRED',
          'message': 'Your clock has expired.',
        };
        return;
      }

      final validation = moveValidator.validateMove(
        current.board,
        move,
        activeTurn: current.activeTurn,
      );
      if (!validation.isValid) {
        rejectionPayload = {
          'roomId': roomId,
          'reasonCode': validation.reasonCode,
          'message': validation.message,
          'move': move.toJson(),
        };
        return;
      }

      final nextBoard = validation.nextBoard!;
      final movedPiece = validation.movedPiece!;
      final capturedPiece = validation.capturedPiece;
      final nextTurn = current.activeTurn.opposite;
      final nextMoveNumber = current.moveCount + 1;
      final checkEval = checkEvaluator.evaluate(
        nextBoard,
        nextTurn,
        moveValidator,
      );

      final updatedState = current.copyWith(
        board: nextBoard,
        activeTurn: nextTurn,
        moveCount: nextMoveNumber,
        redRemainingMs: clockCalc.redRemainingMs,
        blackRemainingMs: clockCalc.blackRemainingMs,
        lastTurnStartedAt: checkEval.isCheckmate ? null : now,
        clearLastTurnStartedAt: checkEval.isCheckmate,
        status: checkEval.isCheckmate
            ? RoomStatus.finished.value
            : RoomStatus.playing.value,
        winnerSide: checkEval.winnerSide?.value,
        endReason:
            checkEval.isCheckmate ? MatchEndReason.checkmate.value : null,
        updatedAt: now,
      );
      roomBoardCache.set(roomId, updatedState);

      if (current.matchId != null) {
        await matchHistoryService.recordMove(
          matchId: current.matchId!,
          roomId: roomId,
          moveNumber: nextMoveNumber,
          turnSide: current.activeTurn,
          pieceType: movedPiece.type.value,
          move: move,
          capturedPiece: capturedPiece,
          isCheck: checkEval.isCheck,
          isCheckmate: checkEval.isCheckmate,
          redRemainingMs: clockCalc.redRemainingMs,
          blackRemainingMs: clockCalc.blackRemainingMs,
          elapsedMoveMs: clockCalc.elapsedMoveMs,
          boardAfterMove: nextBoard,
        );
      }

      if (checkEval.isCheckmate) {
        clockManager.stopRoomClock(roomId);
        clockManager.cancelAllGraceTimersForRoom(roomId);
        await roomService.roomRepository.updateStatus(
          roomId,
          RoomStatus.finished,
          endedAt: now,
          winnerSide: checkEval.winnerSide?.value,
          endReason: MatchEndReason.checkmate.value,
        );
        if (current.matchId != null) {
          await matchHistoryService.finalizeMatch(
            matchId: current.matchId!,
            winnerSide: checkEval.winnerSide,
            endReason: MatchEndReason.checkmate,
          );
        }
        gameEndedPayload = {
          'roomId': roomId,
          'matchId': current.matchId,
          'winnerSide': checkEval.winnerSide?.value,
          'endReason': MatchEndReason.checkmate.value,
          'endedAt': now.toIso8601String(),
          'clocks': {
            'redRemainingMs': clockCalc.redRemainingMs,
            'blackRemainingMs': clockCalc.blackRemainingMs,
          },
        };
      } else {
        clockManager.rescheduleExactTimeout(roomId);
      }

      moveBroadcastPayload = {
        'roomId': roomId,
        'matchId': current.matchId,
        'moveNumber': nextMoveNumber,
        'turnSide': current.activeTurn.value,
        'nextTurn': nextTurn.value,
        'move': {
          ...move.toJson(),
          'piece': movedPiece.toJson(),
          'capturedPiece': capturedPiece?.toJson(),
          'elapsedMoveMs': clockCalc.elapsedMoveMs,
        },
        'check': checkEval.toJson(),
        'clocks': {
          'redRemainingMs': clockCalc.redRemainingMs,
          'blackRemainingMs': clockCalc.blackRemainingMs,
          'incrementMs': current.incrementMs,
        },
        'status': updatedState.status,
        'board': nextBoard.toSnapshotJson(),
        'timestamp': now.toIso8601String(),
      };
    });

    if (timedOutSide != null) {
      connection.sendEvent('game:move_rejected', rejectionPayload!);
      await _handleClockTimeout(roomId, timedOutSide!, timedOutSide!.opposite);
      return;
    }

    if (rejectionPayload != null) {
      connection.sendEvent('game:move_rejected', rejectionPayload!);
      return;
    }

    if (moveBroadcastPayload != null) {
      broadcastToRoom(roomId, 'game:move_broadcast', moveBroadcastPayload!);
    }

    if (gameEndedPayload != null) {
      broadcastToRoom(roomId, 'game:ended', gameEndedPayload!);
    }
  }

  Future<void> _autoRestoreDisconnectedMatches(HubConnection connection) async {
    for (final roomId in roomBoardCache.activeRoomIds) {
      final state = roomBoardCache.get(roomId);
      if (state == null || state.status != RoomStatus.playing.value) {
        continue;
      }
      final side = state.sideForUser(connection.user.userId);
      if (side == null) {
        continue;
      }
      final player = state.players[side];
      if (player != null && !player.isConnected) {
        await _restorePlayerConnection(connection, roomId);
      }
    }
  }

  Future<void> _restorePlayerConnection(
    HubConnection connection,
    String roomId,
  ) async {
    final userId = connection.user.userId;
    final state = roomBoardCache.get(roomId);
    if (state == null) {
      throw const ApiException(
        statusCode: 404,
        code: 'ROOM_NOT_FOUND',
        message: 'Room state is not available for reconnect.',
      );
    }

    final side = state.sideForUser(userId);
    final member = await roomMemberRepository.findByRoomAndUser(roomId, userId);
    if (side == null && member == null) {
      throw const ApiException(
        statusCode: 403,
        code: 'FORBIDDEN',
        message: 'User is not a member of this room.',
      );
    }

    clockManager.cancelReconnectGraceTimer(roomId, userId);
    _subscribeConnectionToRoom(connection, roomId);

    await roomMemberRepository.updateConnectionStatus(
      roomId,
      userId,
      ConnectionStatus.connected,
    );

    final now = _clock();
    RoomGameState updatedState = state;
    if (side != null) {
      updatedState = await roomBoardCache.atomicUpdate(roomId, (current) {
        final base = current ?? state;
        final updatedPlayers = Map<ChessSide, PlayerConnectionInfo>.from(
          base.players,
        );
        final existingPlayer = updatedPlayers[side];
        if (existingPlayer != null) {
          updatedPlayers[side] = existingPlayer.copyWith(
            isConnected: true,
            clearDisconnectedAt: true,
          );
        }
        return base.copyWith(players: updatedPlayers, updatedAt: now);
      });
    }

    final moves = updatedState.matchId == null
        ? const <Map<String, dynamic>>[]
        : (await matchHistoryService.getMovesByMatchId(updatedState.matchId!))
            .map((move) => move.toJson())
            .toList();

    final members = await roomMemberRepository.findByRoomId(roomId);

    broadcastToRoom(roomId, 'room:player_reconnected', {
      'roomId': roomId,
      'userId': userId,
      'side': side?.value,
      'reconnectedAt': now.toIso8601String(),
    });
    broadcastToRoom(roomId, 'room:members_updated', {
      'roomId': roomId,
      'members': members.map((m) => m.toJson()).toList(),
    });

    connection.sendEvent('game:state_restored', {
      'roomId': roomId,
      'matchId': updatedState.matchId,
      'status': updatedState.status,
      'activeTurn': updatedState.activeTurn.value,
      'moveCount': updatedState.moveCount,
      'clocks': {
        'redRemainingMs': updatedState.currentRemainingMs(ChessSide.red, now),
        'blackRemainingMs':
            updatedState.currentRemainingMs(ChessSide.black, now),
        'incrementMs': updatedState.incrementMs,
      },
      'players': {
        for (final entry in updatedState.players.entries)
          entry.key.value: entry.value.toJson(),
      },
      'board': updatedState.board.toSnapshotJson(),
      'moveHistory': moves,
      'restoredAt': now.toIso8601String(),
    });
  }

  Future<void> _handleDisconnect(HubConnection connection) async {
    final userId = connection.user.userId;
    final userSet = _userConnections[userId];
    userSet?.remove(connection);
    if (userSet != null && userSet.isEmpty) {
      _userConnections.remove(userId);
    }

    final affectedRooms = List<String>.of(connection.subscribedRoomIds);
    for (final roomId in affectedRooms) {
      _unsubscribeConnectionFromRoom(connection, roomId);
      if (_userHasActiveConnectionInRoom(userId, roomId)) {
        continue;
      }

      final cached = roomBoardCache.get(roomId);
      final playerSide = cached?.sideForUser(userId);
      if (cached != null &&
          cached.status == RoomStatus.playing.value &&
          playerSide != null) {
        await _markPlayerDisconnected(roomId, userId, playerSide);
      } else {
        await roomMemberRepository.updateConnectionStatus(
          roomId,
          userId,
          ConnectionStatus.disconnected,
          disconnectedAt: _clock(),
        );
        final members = await roomMemberRepository.findByRoomId(roomId);
        broadcastToRoom(roomId, 'room:members_updated', {
          'roomId': roomId,
          'members': members.map((m) => m.toJson()).toList(),
        });
      }
    }
  }

  Future<void> _markPlayerDisconnected(
    String roomId,
    String userId,
    ChessSide side,
  ) async {
    final now = _clock();
    await roomMemberRepository.updateConnectionStatus(
      roomId,
      userId,
      ConnectionStatus.disconnected,
      disconnectedAt: now,
    );

    await roomBoardCache.atomicUpdate(roomId, (current) {
      if (current == null) {
        throw StateError('Room $roomId missing from cache during disconnect.');
      }
      final updatedPlayers = Map<ChessSide, PlayerConnectionInfo>.from(
        current.players,
      );
      final existing = updatedPlayers[side];
      if (existing != null) {
        updatedPlayers[side] = existing.copyWith(
          isConnected: false,
          disconnectedAt: now,
        );
      }
      return current.copyWith(players: updatedPlayers, updatedAt: now);
    });

    clockManager.startReconnectGraceTimer(
      roomId: roomId,
      userId: userId,
      side: side,
    );

    final members = await roomMemberRepository.findByRoomId(roomId);
    broadcastToRoom(roomId, 'room:player_disconnected', {
      'roomId': roomId,
      'userId': userId,
      'side': side.value,
      'disconnectedAt': now.toIso8601String(),
      'graceSecondsRemaining': clockManager.reconnectGracePeriod.inSeconds,
    });
    broadcastToRoom(roomId, 'room:members_updated', {
      'roomId': roomId,
      'members': members.map((m) => m.toJson()).toList(),
    });
  }

  void _handleClockSync(String roomId, Map<String, dynamic> payload) {
    broadcastToRoom(roomId, 'game:clock_sync', payload);
  }

  Future<void> _handleClockTimeout(
    String roomId,
    ChessSide timedOutSide,
    ChessSide winnerSide,
  ) async {
    clockManager.stopRoomClock(roomId);
    clockManager.cancelAllGraceTimersForRoom(roomId);

    final finalized = await roomService.finishMatch(
      roomId: roomId,
      winnerSide: winnerSide,
      endReason: MatchEndReason.timeout,
      overrideRedRemainingMs: timedOutSide == ChessSide.red ? 0 : null,
      overrideBlackRemainingMs: timedOutSide == ChessSide.black ? 0 : null,
    );

    if (finalized == null) {
      return;
    }

    broadcastToRoom(roomId, 'game:ended', {
      'roomId': roomId,
      'matchId': finalized.matchId,
      'winnerSide': winnerSide.value,
      'timedOutSide': timedOutSide.value,
      'endReason': MatchEndReason.timeout.value,
      'endedAt': finalized.updatedAt.toIso8601String(),
      'clocks': {
        'redRemainingMs': finalized.redRemainingMs,
        'blackRemainingMs': finalized.blackRemainingMs,
      },
    });
  }

  Future<void> _handleReconnectGraceExpired(
    String roomId,
    String userId,
    ChessSide forfeitedSide,
    ChessSide winnerSide,
  ) async {
    clockManager.stopRoomClock(roomId);
    clockManager.cancelAllGraceTimersForRoom(roomId);

    final finalized = await roomService.finishMatch(
      roomId: roomId,
      winnerSide: winnerSide,
      endReason: MatchEndReason.disconnectForfeit,
    );

    if (finalized == null) {
      return;
    }

    broadcastToRoom(roomId, 'game:ended', {
      'roomId': roomId,
      'matchId': finalized.matchId,
      'winnerSide': winnerSide.value,
      'forfeitedUserId': userId,
      'forfeitedSide': forfeitedSide.value,
      'endReason': MatchEndReason.disconnectForfeit.value,
      'endedAt': finalized.updatedAt.toIso8601String(),
      'clocks': {
        'redRemainingMs': finalized.redRemainingMs,
        'blackRemainingMs': finalized.blackRemainingMs,
      },
    });
  }

  void _broadcastRoomUpdates(String roomId, RoomSnapshot snapshot) {
    broadcastToRoom(roomId, 'room:members_updated', {
      'roomId': roomId,
      'members': snapshot.members.map((member) => member.toJson()).toList(),
    });
    broadcastToRoom(
      roomId,
      'room:state_sync',
      snapshot.toJson(now: _clock()),
    );
  }

  void _subscribeConnectionToRoom(HubConnection connection, String roomId) {
    connection.subscribedRoomIds.add(roomId);
    _roomConnections
        .putIfAbsent(roomId, () => <HubConnection>{})
        .add(connection);
  }

  void _unsubscribeConnectionFromRoom(HubConnection connection, String roomId) {
    connection.subscribedRoomIds.remove(roomId);
    final roomSet = _roomConnections[roomId];
    roomSet?.remove(connection);
    if (roomSet != null && roomSet.isEmpty) {
      _roomConnections.remove(roomId);
    }
  }

  bool _userHasActiveConnectionInRoom(String userId, String roomId) {
    final roomSet = _roomConnections[roomId];
    if (roomSet == null) {
      return false;
    }
    return roomSet.any((conn) => conn.user.userId == userId && !conn.isClosed);
  }

  String _requireString(Map<String, dynamic> data, String key) {
    final value = data[key];
    if (value is! String || value.trim().isEmpty) {
      throw ApiException(
        statusCode: 400,
        code: 'VALIDATION_ERROR',
        message: 'Field "$key" is required.',
      );
    }
    return value.trim();
  }

  int? _parseInt(Object? raw) {
    if (raw is int) {
      return raw;
    }
    if (raw is num) {
      return raw.toInt();
    }
    if (raw is String) {
      return int.tryParse(raw);
    }
    return null;
  }

  Future<void> dispose() async {
    clockManager.dispose();
    final allConnections = _userConnections.values
        .expand((set) => set)
        .toList();
    _userConnections.clear();
    _roomConnections.clear();
    for (final connection in allConnections) {
      await connection.close();
    }
  }
}
