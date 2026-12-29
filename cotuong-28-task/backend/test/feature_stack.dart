import 'dart:convert';

import 'package:co_tuong_backend/app.dart';
import 'package:co_tuong_backend/cache/room_board_cache.dart';
import 'package:co_tuong_backend/engine/bot_engine.dart';
import 'package:co_tuong_backend/engine/check_evaluator.dart';
import 'package:co_tuong_backend/engine/move_validator.dart';
import 'package:co_tuong_backend/engine/piece_rule_registry.dart';
import 'package:co_tuong_backend/hubs/realtime_hub.dart';
import 'package:co_tuong_backend/models/chess_models.dart';
import 'package:co_tuong_backend/models/user_model.dart';
import 'package:co_tuong_backend/services/auth_service.dart';
import 'package:co_tuong_backend/services/avatar_service.dart';
import 'package:co_tuong_backend/services/board_service.dart';
import 'package:co_tuong_backend/services/bot_game_service.dart';
import 'package:co_tuong_backend/services/call_service.dart';
import 'package:co_tuong_backend/services/chat_filter.dart';
import 'package:co_tuong_backend/services/chat_service.dart';
import 'package:co_tuong_backend/services/clock_manager.dart';
import 'package:co_tuong_backend/services/invitation_service.dart';
import 'package:co_tuong_backend/services/jwt_service.dart';
import 'package:co_tuong_backend/services/match_action_service.dart';
import 'package:co_tuong_backend/services/match_history_service.dart';
import 'package:co_tuong_backend/services/otp_service.dart';
import 'package:co_tuong_backend/services/password_service.dart';
import 'package:co_tuong_backend/services/profile_service.dart';
import 'package:co_tuong_backend/services/registration_service.dart';
import 'package:co_tuong_backend/services/room_service.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

import 'test_fakes.dart';

class InMemoryAvatarStorage implements AvatarStorage {
  final Map<String, List<int>> files = {};

  @override
  Future<void> save(String fileName, List<int> bytes) async {
    files[fileName] = bytes;
  }

  @override
  Future<List<int>?> read(String fileName) async => files[fileName];

  @override
  Future<void> delete(String fileName) async {
    files.remove(fileName);
  }
}

class ApiResult {
  final int status;
  final Map<String, dynamic> body;

  const ApiResult(this.status, this.body);

  String? get errorCode =>
      (body['error'] as Map<String, dynamic>?)?['code'] as String?;

  Map<String, dynamic>? get errorFields {
    final details = (body['error'] as Map<String, dynamic>?)?['details']
        as Map<String, dynamic>?;
    return details?['fields'] as Map<String, dynamic>?;
  }
}

/// The whole backend with storage held in memory.
class FeatureStack {
  final FakeClock clock = FakeClock(DateTime.utc(2026, 12, 29, 10));
  final users = InMemoryUserRepository();
  final profiles = InMemoryProfileRepository();
  final otps = InMemoryOtpRepository();
  final rooms = InMemoryRoomRepository();
  final members = InMemoryRoomMemberRepository();
  final matches = InMemoryMatchHistoryRepository();
  final moves = InMemoryMoveHistoryRepository();
  final savedGames = InMemorySavedGameRepository();
  final chatMessages = InMemoryChatRepository();
  final botGameStore = InMemoryBotGameRepository();
  final mail = FakeOtpDeliveryService();
  final avatars = InMemoryAvatarStorage();
  late final RoomBoardCache cache;

  /// What the fake computer player answers with, in order.
  final List<ChessMove?> botReplies = [];

  /// Time the fake computer player "thinks" on every move.
  Duration botThinking = Duration.zero;

  late final JwtService jwt;
  late final RoomService roomService;
  late final RealtimeHub hub;
  late final MatchActionService matchActions;
  late final ChatService chat;
  late final CallService calls;
  late final BotGameService botGames;
  late final Handler handler;

  FeatureStack({
    Duration requestTimeout = const Duration(seconds: 30),
    Duration ringTimeout = const Duration(seconds: 30),
    List<String> bannedWords = const [],
  }) {
    // Room clocks and services share one time, which only tests move.
    cache = RoomBoardCache(clock: clock.call);
    const passwords = PasswordService(costFactor: 4);
    jwt = JwtService(
      accessSecret: 'feature_access_secret_32_characters',
      refreshSecret: 'feature_refresh_secret_32_characters',
    );
    final otpService = OtpService(
      userRepository: users,
      otpRepository: otps,
      passwordService: passwords,
      deliveryService: mail,
      clock: clock.call,
    );
    final authService = AuthService(
      userRepository: users,
      profileRepository: profiles,
      refreshTokenRepository: InMemoryRefreshTokenRepository(),
      passwordService: passwords,
      jwtService: jwt,
      otpService: otpService,
    );
    final registry = PieceRuleRegistry.assignedDefaults();
    final evaluator = CheckEvaluator(registry);
    final validator = MoveValidator(
      registry: registry,
      checkEvaluator: evaluator,
    );
    final matchHistory = MatchHistoryService(
      matchHistoryRepository: matches,
      moveHistoryRepository: moves,
      clock: clock.call,
    );
    roomService = RoomService(
      roomRepository: rooms,
      roomMemberRepository: members,
      roomBoardCache: cache,
      matchHistoryService: matchHistory,
      passwordService: passwords,
      clock: clock.call,
    );
    final invitations = InvitationService(
      roomRepository: rooms,
      roomMemberRepository: members,
      invitationRepository: InMemoryRoomInvitationRepository(),
      userRepository: users,
      roomService: roomService,
    );
    hub = RealtimeHub(
      jwtService: jwt,
      roomService: roomService,
      roomBoardCache: cache,
      roomMemberRepository: members,
      moveValidator: validator,
      checkEvaluator: evaluator,
      matchHistoryService: matchHistory,
      clockManager: ClockManager(roomBoardCache: cache, clock: clock.call),
      clock: clock.call,
    );
    invitations.notifier = hub;
    final avatarService = AvatarService(storage: avatars);
    matchActions = MatchActionService(
      hub: hub,
      roomBoardCache: cache,
      roomRepository: rooms,
      roomMemberRepository: members,
      savedGameRepository: savedGames,
      userRepository: users,
      matchHistoryService: matchHistory,
      requestTimeout: requestTimeout,
      clock: clock.call,
    );
    chat = ChatService(
      hub: hub,
      roomRepository: rooms,
      roomMemberRepository: members,
      userRepository: users,
      chatRepository: chatMessages,
      roomBoardCache: cache,
      bannedWords: BannedWordsFilter(words: bannedWords),
      clock: clock.call,
    );
    calls = CallService(
      hub: hub,
      roomRepository: rooms,
      roomMemberRepository: members,
      ringTimeout: ringTimeout,
      clock: clock.call,
    );
    botGames = BotGameService(
      repository: botGameStore,
      roomService: roomService,
      clock: clock.call,
      findMove: (pieces, side, level, budget) async {
        clock.advance(botThinking);
        return botReplies.isEmpty ? null : botReplies.removeAt(0);
      },
    );
    handler = createBackendHandler(
      authService: authService,
      boardService: BoardService(
        roomBoardCache: cache,
        roomRepository: rooms,
        roomMemberRepository: members,
        moveValidator: validator,
        checkEvaluator: evaluator,
      ),
      invitationService: invitations,
      jwtService: jwt,
      realtimeHub: hub,
      features: FeatureServices(
        registrationService: RegistrationService(
          userRepository: users,
          profileRepository: profiles,
          otpService: otpService,
          passwordService: passwords,
          avatarService: avatarService,
          clock: clock.call,
        ),
        profileService: ProfileService(
          userRepository: users,
          profileRepository: profiles,
          avatarService: avatarService,
          clock: clock.call,
        ),
        avatarService: avatarService,
        roomService: roomService,
        matchActions: matchActions,
        chat: chat,
        calls: calls,
        botGames: botGames,
      ),
    );
  }

  UserModel addUser(String id) {
    final user = UserModel(
      id: id,
      username: '${id}_name',
      email: '$id@example.com',
      passwordHash: 'not-used',
      status: UserStatus.active,
      createdAt: clock.current,
      activatedAt: clock.current,
      updatedAt: clock.current,
    );
    users.seed(user);
    return user;
  }

  /// Opens a socket for a stored user.
  FakeWebSocketChannel connect(String userId) {
    final channel = FakeWebSocketChannel();
    final token = jwt.issueAccessToken(users.store[userId]!);
    hub.attachConnection(jwt.verifyAccessToken(token), channel);
    return channel;
  }

  Future<ApiResult> request(
    String method,
    String path, {
    String? userId,
    Map<String, dynamic>? body,
  }) async {
    final response = await handler(
      Request(
        method,
        Uri.parse('http://localhost$path'),
        headers: {
          if (userId != null)
            'authorization':
                'Bearer ${jwt.issueAccessToken(users.store[userId]!)}',
          'content-type': 'application/json',
        },
        body: body == null ? null : jsonEncode(body),
      ),
    );
    final text = await response.readAsString();
    return ApiResult(
      response.statusCode,
      text.isEmpty ? {} : jsonDecode(text) as Map<String, dynamic>,
    );
  }

  /// Creates a room with [red] as host and seats [black] in it.
  Future<String> seatTwo(
    String red,
    String black, {
    int? timeMinutes = 10,
  }) async {
    final snapshot = await roomService.createRoom(
      red,
      CreateRoomRequest(name: 'Ban co so 1', timeMinutes: timeMinutes),
    );
    await roomService.joinRoom(roomId: snapshot.room.id, userId: black);
    return snapshot.room.id;
  }

  /// Both players sit down, get ready and start.
  Future<String> startGame(
    String red,
    String black, {
    int? timeMinutes = 10,
  }) async {
    final roomId = await seatTwo(red, black, timeMinutes: timeMinutes);
    for (final userId in [red, black]) {
      await roomService.setMemberReady(
        roomId: roomId,
        userId: userId,
        isReady: true,
      );
    }
    await roomService.startMatch(roomId: roomId, requesterId: red);
    return roomId;
  }

  Future<void> dispose() => hub.dispose();
}

/// Plays one move over the socket and waits until the server accepts it.
Future<void> playMove(
  FakeWebSocketChannel mover,
  FakeWebSocketChannel watcher,
  String roomId,
  ChessMove move,
) async {
  final seen = watcher.receivedEvents
      .where((event) => event['event'] == 'game:move_broadcast')
      .length;
  mover.sendFromClient('game:make_move', {'roomId': roomId, ...move.toJson()});
  await watcher.waitForEvent('game:move_broadcast', skipCount: seen);
}

/// Waits until the socket got this event and returns its data.
Future<Map<String, dynamic>> eventData(
  FakeWebSocketChannel channel,
  String name, {
  int skipCount = 0,
}) async {
  final event = await channel.waitForEvent(name, skipCount: skipCount);
  return event['data'] as Map<String, dynamic>;
}

/// Lets queued events and timers run.
Future<void> settle([int milliseconds = 30]) =>
    Future<void>.delayed(Duration(milliseconds: milliseconds));

Matcher throwsApi(String code) => throwsA(
      isA<Exception>().having(
        (error) => (error as dynamic).code,
        'code',
        code,
      ),
    );

/// A red chariot move and a black chariot move that can be repeated for ever.
const redOut = ChessMove(fromRow: 9, fromCol: 0, toRow: 8, toCol: 0);
const redBack = ChessMove(fromRow: 8, fromCol: 0, toRow: 9, toCol: 0);
const blackOut = ChessMove(fromRow: 0, fromCol: 0, toRow: 1, toCol: 0);
const blackBack = ChessMove(fromRow: 1, fromCol: 0, toRow: 0, toCol: 0);
