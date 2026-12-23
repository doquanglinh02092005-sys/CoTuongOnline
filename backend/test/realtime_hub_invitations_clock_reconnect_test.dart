import 'dart:convert';

import 'package:co_tuong_backend/app.dart';
import 'package:co_tuong_backend/cache/room_board_cache.dart';
import 'package:co_tuong_backend/engine/check_evaluator.dart';
import 'package:co_tuong_backend/engine/move_validator.dart';
import 'package:co_tuong_backend/engine/piece_rule_registry.dart';
import 'package:co_tuong_backend/hubs/realtime_hub.dart';
import 'package:co_tuong_backend/models/match_history_model.dart';
import 'package:co_tuong_backend/models/room_member_model.dart';
import 'package:co_tuong_backend/models/room_model.dart';
import 'package:co_tuong_backend/models/user_model.dart';
import 'package:co_tuong_backend/services/auth_service.dart';
import 'package:co_tuong_backend/services/board_service.dart';
import 'package:co_tuong_backend/services/clock_manager.dart';
import 'package:co_tuong_backend/services/invitation_service.dart';
import 'package:co_tuong_backend/services/jwt_service.dart';
import 'package:co_tuong_backend/services/match_history_service.dart';
import 'package:co_tuong_backend/services/otp_service.dart';
import 'package:co_tuong_backend/services/password_service.dart';
import 'package:co_tuong_backend/services/room_service.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

import 'test_fakes.dart';

void main() {
  group('MC 37, MC 38, MC 18, MC 77, MC 78, MC 79 - Realtime Hub, Invitations, Moves, Clock & Reconnect', () {
    late InMemoryUserRepository userRepo;
    late InMemoryProfileRepository profileRepo;
    late InMemoryOtpRepository otpRepo;
    late InMemoryRefreshTokenRepository refreshRepo;
    late InMemoryRoomRepository roomRepo;
    late InMemoryRoomMemberRepository memberRepo;
    late InMemoryRoomInvitationRepository invitationRepo;
    late InMemoryMatchHistoryRepository matchRepo;
    late InMemoryMoveHistoryRepository moveRepo;
    late RoomBoardCache cache;
    late JwtService jwtService;
    late ClockManager clockManager;
    late RealtimeHub hub;
    late Handler handler;
    late String redToken;
    late String blackToken;

    void setupStack({
      Duration syncInterval = const Duration(milliseconds: 80),
      Duration reconnectGrace = const Duration(milliseconds: 250),
    }) {
      userRepo = InMemoryUserRepository();
      profileRepo = InMemoryProfileRepository();
      otpRepo = InMemoryOtpRepository();
      refreshRepo = InMemoryRefreshTokenRepository();
      roomRepo = InMemoryRoomRepository();
      memberRepo = InMemoryRoomMemberRepository();
      invitationRepo = InMemoryRoomInvitationRepository();
      matchRepo = InMemoryMatchHistoryRepository();
      moveRepo = InMemoryMoveHistoryRepository();
      cache = RoomBoardCache();

      const passwordService = PasswordService(costFactor: 4);
      jwtService = JwtService(
        accessSecret: 'hub_access_secret_32_characters_min',
        refreshSecret: 'hub_refresh_secret_32_characters_min',
      );
      final otpService = OtpService(
        userRepository: userRepo,
        otpRepository: otpRepo,
        passwordService: passwordService,
        deliveryService: FakeOtpDeliveryService(),
      );
      final authService = AuthService(
        userRepository: userRepo,
        profileRepository: profileRepo,
        refreshTokenRepository: refreshRepo,
        passwordService: passwordService,
        jwtService: jwtService,
        otpService: otpService,
      );
      final registry = PieceRuleRegistry.assignedDefaults();
      final evaluator = CheckEvaluator(registry);
      final validator = MoveValidator(
        registry: registry,
        checkEvaluator: evaluator,
      );
      final boardService = BoardService(
        roomBoardCache: cache,
        roomRepository: roomRepo,
        roomMemberRepository: memberRepo,
        moveValidator: validator,
        checkEvaluator: evaluator,
      );
      final matchHistoryService = MatchHistoryService(
        matchHistoryRepository: matchRepo,
        moveHistoryRepository: moveRepo,
      );
      final roomService = RoomService(
        roomRepository: roomRepo,
        roomMemberRepository: memberRepo,
        roomBoardCache: cache,
        matchHistoryService: matchHistoryService,
      );
      final invitationService = InvitationService(
        roomRepository: roomRepo,
        roomMemberRepository: memberRepo,
        invitationRepository: invitationRepo,
        userRepository: userRepo,
        roomService: roomService,
      );
      clockManager = ClockManager(
        roomBoardCache: cache,
        syncInterval: syncInterval,
        reconnectGracePeriod: reconnectGrace,
      );
      hub = RealtimeHub(
        jwtService: jwtService,
        roomService: roomService,
        roomBoardCache: cache,
        roomMemberRepository: memberRepo,
        moveValidator: validator,
        checkEvaluator: evaluator,
        matchHistoryService: matchHistoryService,
        clockManager: clockManager,
      );
      invitationService.notifier = hub;
      handler = createBackendHandler(
        authService: authService,
        boardService: boardService,
        invitationService: invitationService,
        jwtService: jwtService,
        realtimeHub: hub,
      );

      final now = DateTime.now().toUtc();
      final redUser = UserModel(
        id: 'user-red',
        username: 'redPlayer',
        email: 'red@example.com',
        passwordHash: passwordService.hashPassword('pass123'),
        status: UserStatus.active,
        createdAt: now,
        activatedAt: now,
        updatedAt: now,
      );
      final blackUser = UserModel(
        id: 'user-black',
        username: 'blackPlayer',
        email: 'black@example.com',
        passwordHash: passwordService.hashPassword('pass123'),
        status: UserStatus.active,
        createdAt: now,
        activatedAt: now,
        updatedAt: now,
      );
      userRepo.seed(redUser);
      userRepo.seed(blackUser);
      redToken = jwtService.issueAccessToken(redUser);
      blackToken = jwtService.issueAccessToken(blackUser);
    }

    tearDown(() async {
      await hub.dispose();
    });

    test('MC 37 - rejects unauthenticated /ws/hub handshake with 401', () async {
      setupStack();
      final res = await handler(
        Request('GET', Uri.parse('http://localhost/ws/hub')),
      );
      expect(res.statusCode, 401);
      final body = jsonDecode(await res.readAsString()) as Map<String, dynamic>;
      expect((body['error'] as Map<String, dynamic>)['code'], 'UNAUTHORIZED');
    });

    test('MC 38 - rejects invitation and notifies sender via invitation:rejected', () async {
      setupStack();
      final now = DateTime.now().toUtc();
      roomRepo.seed(
        RoomModel(
          id: 'room-reject',
          roomCode: '777888',
          hostUserId: 'user-red',
          status: RoomStatus.waiting,
          timeControlSeconds: 600,
          createdAt: now,
        ),
      );
      memberRepo.seed(
        RoomMemberModel(
          id: 'mem-r1',
          roomId: 'room-reject',
          userId: 'user-red',
          role: RoomMemberRole.red,
          isReady: false,
          joinedAt: now,
        ),
      );

      final redChannel = FakeWebSocketChannel();
      hub.attachConnection(jwtService.verifyAccessToken(redToken), redChannel);

      final inviteRes = await handler(
        Request(
          'POST',
          Uri.parse('http://localhost/api/rooms/room-reject/invitations'),
          headers: {
            'authorization': 'Bearer $redToken',
            'content-type': 'application/json',
          },
          body: jsonEncode({'receiverId': 'user-black'}),
        ),
      );
      final invitationId = ((jsonDecode(await inviteRes.readAsString())
          as Map<String, dynamic>)['invitation'] as Map<String, dynamic>)['id']
          as String;

      final rejectRes = await handler(
        Request(
          'POST',
          Uri.parse('http://localhost/api/invitations/$invitationId/reject'),
          headers: {'authorization': 'Bearer $blackToken'},
        ),
      );
      expect(rejectRes.statusCode, 200);

      final rejectedPush = await redChannel.waitForEvent('invitation:rejected');
      expect(
        ((rejectedPush['data'] as Map<String, dynamic>)['invitation']
            as Map<String, dynamic>)['status'],
        'rejected',
      );
    });

    test('MC 38 & MC 37 - sends, accepts/rejects invitations with realtime push and room sync', () async {
      setupStack();
      final now = DateTime.now().toUtc();
      roomRepo.seed(
        RoomModel(
          id: 'room-1',
          roomCode: '654321',
          hostUserId: 'user-red',
          status: RoomStatus.waiting,
          timeControlSeconds: 600,
          createdAt: now,
        ),
      );
      memberRepo.seed(
        RoomMemberModel(
          id: 'mem-1',
          roomId: 'room-1',
          userId: 'user-red',
          role: RoomMemberRole.red,
          isReady: false,
          joinedAt: now,
        ),
      );

      final redChannel = FakeWebSocketChannel();
      final blackChannel = FakeWebSocketChannel();
      hub.attachConnection(jwtService.verifyAccessToken(redToken), redChannel);
      hub.attachConnection(
        jwtService.verifyAccessToken(blackToken),
        blackChannel,
      );

      redChannel.sendFromClient('room:join', {'roomId': 'room-1'});
      await redChannel.waitForEvent('room:state_sync');

      final inviteRes = await handler(
        Request(
          'POST',
          Uri.parse('http://localhost/api/rooms/room-1/invitations'),
          headers: {
            'authorization': 'Bearer $redToken',
            'content-type': 'application/json',
          },
          body: jsonEncode({'receiverId': 'user-black'}),
        ),
      );
      expect(inviteRes.statusCode, 201);
      final inviteBody =
          jsonDecode(await inviteRes.readAsString()) as Map<String, dynamic>;
      final invitationId =
          (inviteBody['invitation'] as Map<String, dynamic>)['id'] as String;

      final receivedPush = await blackChannel.waitForEvent('invitation:received');
      expect(
        ((receivedPush['data'] as Map<String, dynamic>)['invitation']
            as Map<String, dynamic>)['id'],
        invitationId,
      );

      final duplicateRes = await handler(
        Request(
          'POST',
          Uri.parse('http://localhost/api/rooms/room-1/invitations'),
          headers: {
            'authorization': 'Bearer $redToken',
            'content-type': 'application/json',
          },
          body: jsonEncode({'receiverId': 'user-black'}),
        ),
      );
      expect(duplicateRes.statusCode, 409);

      final pendingRes = await handler(
        Request(
          'GET',
          Uri.parse('http://localhost/api/invitations/pending'),
          headers: {'authorization': 'Bearer $blackToken'},
        ),
      );
      expect(pendingRes.statusCode, 200);
      final pendingList = (jsonDecode(await pendingRes.readAsString())
          as Map<String, dynamic>)['invitations'] as List<dynamic>;
      expect(pendingList.length, 1);

      final acceptRes = await handler(
        Request(
          'POST',
          Uri.parse('http://localhost/api/invitations/$invitationId/accept'),
          headers: {'authorization': 'Bearer $blackToken'},
        ),
      );
      expect(acceptRes.statusCode, 200);

      final acceptedPush = await redChannel.waitForEvent('invitation:accepted');
      expect(
        ((acceptedPush['data'] as Map<String, dynamic>)['invitation']
            as Map<String, dynamic>)['status'],
        'accepted',
      );
      final membersUpdated = await redChannel.waitForEvent(
        'room:members_updated',
        skipCount: 1,
      );
      final members =
          (membersUpdated['data'] as Map<String, dynamic>)['members']
              as List<dynamic>;
      expect(members.length, 2);
    });

    test('MC 18 & MC 78 - rejects invalid move only to sender, broadcasts valid move and persists history', () async {
      setupStack();
      final now = DateTime.now().toUtc();
      roomRepo.seed(
        RoomModel(
          id: 'room-move',
          roomCode: '111222',
          hostUserId: 'user-red',
          status: RoomStatus.waiting,
          timeControlSeconds: 600,
          incrementSeconds: 2,
          createdAt: now,
        ),
      );

      final redChannel = FakeWebSocketChannel();
      final blackChannel = FakeWebSocketChannel();
      hub.attachConnection(jwtService.verifyAccessToken(redToken), redChannel);
      hub.attachConnection(
        jwtService.verifyAccessToken(blackToken),
        blackChannel,
      );

      redChannel.sendFromClient('room:join', {'roomId': 'room-move'});
      await redChannel.waitForEvent('room:state_sync');
      blackChannel.sendFromClient('room:join', {'roomId': 'room-move'});
      await blackChannel.waitForEvent('room:state_sync');

      redChannel.sendFromClient('room:ready', {
        'roomId': 'room-move',
        'isReady': true,
      });
      blackChannel.sendFromClient('room:ready', {
        'roomId': 'room-move',
        'isReady': true,
      });
      await blackChannel.waitForEvent('room:members_updated', skipCount: 2);

      redChannel.sendFromClient('room:start', {'roomId': 'room-move'});
      final startedSync = await redChannel.waitForEvent(
        'room:state_sync',
        skipCount: 4,
      );
      expect(
        ((startedSync['data'] as Map<String, dynamic>)['room']
            as Map<String, dynamic>)['status'],
        'playing',
      );

      redChannel.sendFromClient('game:make_move', {
        'roomId': 'room-move',
        'fromRow': 9,
        'fromCol': 4,
        'toRow': 8,
        'toCol': 3,
      });
      final rejected = await redChannel.waitForEvent('game:move_rejected');
      expect(
        (rejected['data'] as Map<String, dynamic>)['reasonCode'],
        'ILLEGAL_PIECE_MOVE',
      );
      expect(
        blackChannel.receivedEvents
            .where((e) => e['event'] == 'game:move_rejected'),
        isEmpty,
      );

      redChannel.sendFromClient('game:make_move', {
        'roomId': 'room-move',
        'fromRow': 9,
        'fromCol': 3,
        'toRow': 8,
        'toCol': 4,
      });

      final redBroadcast = await redChannel.waitForEvent('game:move_broadcast');
      final blackBroadcast =
          await blackChannel.waitForEvent('game:move_broadcast');
      final bData = blackBroadcast['data'] as Map<String, dynamic>;
      expect(redBroadcast['data']['moveNumber'], 1);
      expect(bData['turnSide'], 'red');
      expect(bData['nextTurn'], 'black');

      final ongoingMatch = await matchRepo.findOngoingByRoomId('room-move');
      expect(ongoingMatch, isNotNull);
      final recordedMoves = await moveRepo.findByMatchId(ongoingMatch!.id);
      expect(recordedMoves.length, 1);
      expect(recordedMoves.first.pieceType, 'advisor');
      expect(recordedMoves.first.fromRow, 9);
      expect(recordedMoves.first.fromCol, 3);
      expect(recordedMoves.first.toRow, 8);
      expect(recordedMoves.first.toCol, 4);
    });

    test('MC 77 - detects timeout automatically and broadcasts game:ended', () async {
      setupStack(syncInterval: const Duration(milliseconds: 40));
      final now = DateTime.now().toUtc();
      roomRepo.seed(
        RoomModel(
          id: 'room-timeout',
          roomCode: '333444',
          hostUserId: 'user-red',
          status: RoomStatus.waiting,
          timeControlSeconds: 1,
          createdAt: now,
        ),
      );

      final redChannel = FakeWebSocketChannel();
      final blackChannel = FakeWebSocketChannel();
      hub.attachConnection(jwtService.verifyAccessToken(redToken), redChannel);
      hub.attachConnection(
        jwtService.verifyAccessToken(blackToken),
        blackChannel,
      );

      redChannel.sendFromClient('room:join', {'roomId': 'room-timeout'});
      await redChannel.waitForEvent('room:state_sync');
      blackChannel.sendFromClient('room:join', {'roomId': 'room-timeout'});
      await blackChannel.waitForEvent('room:state_sync');

      redChannel.sendFromClient('room:ready', {
        'roomId': 'room-timeout',
        'isReady': true,
      });
      blackChannel.sendFromClient('room:ready', {
        'roomId': 'room-timeout',
        'isReady': true,
      });
      await blackChannel.waitForEvent('room:members_updated', skipCount: 2);

      redChannel.sendFromClient('room:start', {'roomId': 'room-timeout'});
      await redChannel.waitForEvent('game:clock_sync');

      final endedEvent = await blackChannel.waitForEvent(
        'game:ended',
        timeout: const Duration(seconds: 3),
      );
      final endedData = endedEvent['data'] as Map<String, dynamic>;
      expect(endedData['endReason'], 'timeout');
      expect(endedData['winnerSide'], 'black');

      final updatedRoom = await roomRepo.findById('room-timeout');
      expect(updatedRoom!.status, RoomStatus.finished);
      expect(updatedRoom.endReason, 'timeout');
    });

    test('MC 79 - preserves board/clocks on disconnect, restores on reconnect, and forfeits after grace expiry', () async {
      setupStack(
        syncInterval: const Duration(milliseconds: 500),
        reconnectGrace: const Duration(milliseconds: 220),
      );
      final now = DateTime.now().toUtc();
      roomRepo.seed(
        RoomModel(
          id: 'room-reconnect',
          roomCode: '555666',
          hostUserId: 'user-red',
          status: RoomStatus.waiting,
          timeControlSeconds: 600,
          createdAt: now,
        ),
      );

      final redChannel = FakeWebSocketChannel();
      final blackChannel = FakeWebSocketChannel();
      hub.attachConnection(jwtService.verifyAccessToken(redToken), redChannel);
      hub.attachConnection(
        jwtService.verifyAccessToken(blackToken),
        blackChannel,
      );

      redChannel.sendFromClient('room:join', {'roomId': 'room-reconnect'});
      await redChannel.waitForEvent('room:state_sync');
      blackChannel.sendFromClient('room:join', {'roomId': 'room-reconnect'});
      await blackChannel.waitForEvent('room:state_sync');

      redChannel.sendFromClient('room:ready', {
        'roomId': 'room-reconnect',
        'isReady': true,
      });
      blackChannel.sendFromClient('room:ready', {
        'roomId': 'room-reconnect',
        'isReady': true,
      });
      await blackChannel.waitForEvent('room:members_updated', skipCount: 2);

      redChannel.sendFromClient('room:start', {'roomId': 'room-reconnect'});
      await redChannel.waitForEvent('room:state_sync', skipCount: 4);

      redChannel.sendFromClient('game:make_move', {
        'roomId': 'room-reconnect',
        'fromRow': 9,
        'fromCol': 4,
        'toRow': 8,
        'toCol': 4,
      });
      await blackChannel.waitForEvent('game:move_broadcast');

      await redChannel.disconnectFromClient();
      final disconnectNotice =
          await blackChannel.waitForEvent('room:player_disconnected');
      expect(
        (disconnectNotice['data'] as Map<String, dynamic>)['userId'],
        'user-red',
      );
      expect(cache.get('room-reconnect')!.moveCount, 1);

      final redReconnected = FakeWebSocketChannel();
      hub.attachConnection(
        jwtService.verifyAccessToken(redToken),
        redReconnected,
      );

      final restoredEvent =
          await redReconnected.waitForEvent('game:state_restored');
      final restoredData = restoredEvent['data'] as Map<String, dynamic>;
      expect(restoredData['moveCount'], 1);
      expect(restoredData['activeTurn'], 'black');
      expect((restoredData['moveHistory'] as List<dynamic>).length, 1);
      await blackChannel.waitForEvent('room:player_reconnected');

      await redReconnected.disconnectFromClient();
      await blackChannel.waitForEvent('room:player_disconnected', skipCount: 1);

      final forfeitEnded = await blackChannel.waitForEvent(
        'game:ended',
        timeout: const Duration(seconds: 2),
      );
      final forfeitData = forfeitEnded['data'] as Map<String, dynamic>;
      expect(forfeitData['endReason'], 'disconnect_forfeit');
      expect(forfeitData['winnerSide'], 'black');

      final finishedMatch = matchRepo.store.values.first;
      expect(finishedMatch.result, MatchResult.blackWin);
      expect(finishedMatch.endReason, MatchEndReason.disconnectForfeit);
    });
  });
}
