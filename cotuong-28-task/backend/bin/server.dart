import 'dart:async';
import 'dart:io';

import 'package:shelf/shelf_io.dart' as shelf_io;

import 'package:co_tuong_backend/app.dart';
import 'package:co_tuong_backend/cache/room_board_cache.dart';
import 'package:co_tuong_backend/config/database.dart';
import 'package:co_tuong_backend/config/env_config.dart';
import 'package:co_tuong_backend/config/index_initializer.dart';
import 'package:co_tuong_backend/engine/check_evaluator.dart';
import 'package:co_tuong_backend/engine/move_validator.dart';
import 'package:co_tuong_backend/engine/piece_rule_registry.dart';
import 'package:co_tuong_backend/hubs/realtime_hub.dart';
import 'package:co_tuong_backend/jobs/unactivated_account_cleanup_job.dart';
import 'package:co_tuong_backend/repositories/mongo_auth_repositories.dart';
import 'package:co_tuong_backend/repositories/mongo_game_repositories.dart';
import 'package:co_tuong_backend/repositories/mongo_match_repositories.dart';
import 'package:co_tuong_backend/repositories/mongo_room_repositories.dart';
import 'package:co_tuong_backend/services/auth_service.dart';
import 'package:co_tuong_backend/services/avatar_service.dart';
import 'package:co_tuong_backend/services/bot_game_service.dart';
import 'package:co_tuong_backend/services/call_service.dart';
import 'package:co_tuong_backend/services/chat_filter.dart';
import 'package:co_tuong_backend/services/chat_service.dart';
import 'package:co_tuong_backend/services/match_action_service.dart';
import 'package:co_tuong_backend/services/profile_service.dart';
import 'package:co_tuong_backend/services/registration_service.dart';
import 'package:co_tuong_backend/services/smtp_otp_delivery_service.dart';
import 'package:co_tuong_backend/services/board_service.dart';
import 'package:co_tuong_backend/services/clock_manager.dart';
import 'package:co_tuong_backend/services/invitation_service.dart';
import 'package:co_tuong_backend/services/jwt_service.dart';
import 'package:co_tuong_backend/services/match_history_service.dart';
import 'package:co_tuong_backend/services/otp_delivery_service.dart';
import 'package:co_tuong_backend/services/otp_service.dart';
import 'package:co_tuong_backend/services/password_service.dart';
import 'package:co_tuong_backend/services/room_service.dart';
import 'package:co_tuong_backend/services/unactivated_account_cleanup_service.dart';

Future<void> main() async {
  final config = EnvConfig.load();
  final database = MongoDatabase(config.mongoUri);
  await database.connect();

  final indexInitializer = IndexInitializer(database.db);
  await indexInitializer.ensureIndexes();

  final userRepository = MongoUserRepository(database.db);
  final profileRepository = MongoProfileRepository(database.db);
  final otpRepository = MongoOtpRepository(database.db);
  final refreshTokenRepository = MongoRefreshTokenRepository(database.db);
  final roomRepository = MongoRoomRepository(database.db);
  final roomMemberRepository = MongoRoomMemberRepository(database.db);
  final invitationRepository = MongoRoomInvitationRepository(database.db);
  final matchHistoryRepository = MongoMatchHistoryRepository(database.db);
  final moveHistoryRepository = MongoMoveHistoryRepository(database.db);

  final passwordService = PasswordService(costFactor: config.bcryptCost);
  final jwtService = JwtService(
    accessSecret: config.jwtAccessSecret,
    refreshSecret: config.jwtRefreshSecret,
    accessTtl: config.jwtAccessTtl,
    refreshTtl: config.jwtRefreshTtl,
  );
  final otpService = OtpService(
    userRepository: userRepository,
    otpRepository: otpRepository,
    passwordService: passwordService,
    deliveryService: config.smtpHost.isEmpty
        ? const ConsoleOtpDeliveryService()
        : SmtpOtpDeliveryService(
            host: config.smtpHost,
            port: config.smtpPort,
            username: config.smtpUsername,
            password: config.smtpPassword,
            from: config.smtpFrom,
            ssl: config.smtpSsl,
            validFor: config.otpTtl,
          ),
    otpTtl: config.otpTtl,
    maxAttempts: config.otpMaxAttempts,
  );
  final authService = AuthService(
    userRepository: userRepository,
    profileRepository: profileRepository,
    refreshTokenRepository: refreshTokenRepository,
    passwordService: passwordService,
    jwtService: jwtService,
    otpService: otpService,
  );

  final roomBoardCache = RoomBoardCache(idleTtl: config.roomCacheIdleTtl);
  final ruleRegistry = PieceRuleRegistry.assignedDefaults();
  final checkEvaluator = CheckEvaluator(ruleRegistry);
  final moveValidator = MoveValidator(
    registry: ruleRegistry,
    checkEvaluator: checkEvaluator,
  );
  final boardService = BoardService(
    roomBoardCache: roomBoardCache,
    roomRepository: roomRepository,
    roomMemberRepository: roomMemberRepository,
    moveValidator: moveValidator,
    checkEvaluator: checkEvaluator,
  );
  final matchHistoryService = MatchHistoryService(
    matchHistoryRepository: matchHistoryRepository,
    moveHistoryRepository: moveHistoryRepository,
  );
  final roomService = RoomService(
    roomRepository: roomRepository,
    roomMemberRepository: roomMemberRepository,
    roomBoardCache: roomBoardCache,
    matchHistoryService: matchHistoryService,
  );
  final invitationService = InvitationService(
    roomRepository: roomRepository,
    roomMemberRepository: roomMemberRepository,
    invitationRepository: invitationRepository,
    userRepository: userRepository,
    roomService: roomService,
  );
  final clockManager = ClockManager(
    roomBoardCache: roomBoardCache,
    syncInterval: config.clockSyncInterval,
    reconnectGracePeriod: config.reconnectGracePeriod,
  );
  final realtimeHub = RealtimeHub(
    jwtService: jwtService,
    roomService: roomService,
    roomBoardCache: roomBoardCache,
    roomMemberRepository: roomMemberRepository,
    moveValidator: moveValidator,
    checkEvaluator: checkEvaluator,
    matchHistoryService: matchHistoryService,
    clockManager: clockManager,
  );
  invitationService.notifier = realtimeHub;

  final avatarService = AvatarService(
    storage: FileAvatarStorage(config.avatarDirectory),
  );
  final botGames = BotGameService(
    repository: MongoBotGameRepository(database.db),
    roomService: roomService,
  );
  final features = FeatureServices(
    registrationService: RegistrationService(
      userRepository: userRepository,
      profileRepository: profileRepository,
      otpService: otpService,
      passwordService: passwordService,
      avatarService: avatarService,
    ),
    profileService: ProfileService(
      userRepository: userRepository,
      profileRepository: profileRepository,
      avatarService: avatarService,
    ),
    avatarService: avatarService,
    roomService: roomService,
    matchActions: MatchActionService(
      hub: realtimeHub,
      roomBoardCache: roomBoardCache,
      roomRepository: roomRepository,
      roomMemberRepository: roomMemberRepository,
      savedGameRepository: MongoSavedGameRepository(database.db),
      userRepository: userRepository,
      matchHistoryService: matchHistoryService,
    ),
    chat: ChatService(
      hub: realtimeHub,
      roomRepository: roomRepository,
      roomMemberRepository: roomMemberRepository,
      userRepository: userRepository,
      chatRepository: MongoChatRepository(database.db),
      roomBoardCache: roomBoardCache,
      bannedWords: BannedWordsFilter(file: File(config.bannedWordsFile)),
    ),
    calls: CallService(
      hub: realtimeHub,
      roomRepository: roomRepository,
      roomMemberRepository: roomMemberRepository,
    ),
    botGames: botGames,
  );

  final cleanupService = UnactivatedAccountCleanupService(
    userRepository: userRepository,
    profileRepository: profileRepository,
    otpRepository: otpRepository,
    accountTtl: config.unactivatedAccountTtl,
  );
  final cleanupJob = UnactivatedAccountCleanupJob(
    cleanupService: cleanupService,
    cronExpression: config.cleanupCron,
  );
  cleanupJob.start();

  final handler = createBackendHandler(
    authService: authService,
    boardService: boardService,
    invitationService: invitationService,
    jwtService: jwtService,
    realtimeHub: realtimeHub,
    features: features,
  );

  // MC-36: idle rooms close; computer games end when the clock runs out.
  final idleRoomTimer = Timer.periodic(const Duration(minutes: 1), (_) {
    unawaited(realtimeHub.closeIdleRooms());
  });
  final botClockTimer = Timer.periodic(const Duration(seconds: 5), (_) {
    unawaited(botGames.expireClocks());
  });

  final server = await shelf_io.serve(handler, config.host, config.port);
  print(
    'CoTuongOnline backend listening on http://${server.address.host}:${server.port}',
  );

  Future<void> shutdown() async {
    idleRoomTimer.cancel();
    botClockTimer.cancel();
    await cleanupJob.stop();
    await realtimeHub.dispose();
    await server.close(force: true);
    await database.close();
  }

  ProcessSignal.sigint.watch().listen((_) async {
    await shutdown();
    exit(0);
  });
}
