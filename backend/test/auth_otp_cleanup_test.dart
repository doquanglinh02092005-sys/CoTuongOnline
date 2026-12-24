import 'dart:convert';

import 'package:co_tuong_backend/app.dart';
import 'package:co_tuong_backend/cache/room_board_cache.dart';
import 'package:co_tuong_backend/engine/check_evaluator.dart';
import 'package:co_tuong_backend/engine/move_validator.dart';
import 'package:co_tuong_backend/engine/piece_rule_registry.dart';
import 'package:co_tuong_backend/hubs/realtime_hub.dart';
import 'package:co_tuong_backend/models/otp_model.dart';
import 'package:co_tuong_backend/models/profile_model.dart';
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
import 'package:co_tuong_backend/services/unactivated_account_cleanup_service.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

import 'test_fakes.dart';

void main() {
  group('MC 62, MC 63, MC 64 - Auth, JWT, Refresh & Logout', () {
    late FakeClock fakeClock;
    late InMemoryUserRepository userRepo;
    late InMemoryProfileRepository profileRepo;
    late InMemoryOtpRepository otpRepo;
    late InMemoryRefreshTokenRepository refreshRepo;
    late FakeOtpDeliveryService otpDelivery;
    late PasswordService passwordService;
    late JwtService jwtService;
    late Handler handler;
    late RealtimeHub hub;

    setUp(() {
      fakeClock = FakeClock(DateTime.utc(2026, 12, 17, 10, 0, 0));
      userRepo = InMemoryUserRepository();
      profileRepo = InMemoryProfileRepository();
      otpRepo = InMemoryOtpRepository();
      refreshRepo = InMemoryRefreshTokenRepository();
      otpDelivery = FakeOtpDeliveryService();
      passwordService = const PasswordService(costFactor: 4);
      jwtService = JwtService(
        accessSecret: 'test_access_secret_32_characters_min',
        refreshSecret: 'test_refresh_secret_32_characters_min',
        accessTtl: const Duration(minutes: 15),
        refreshTtl: const Duration(days: 7),
        clock: fakeClock.call,
      );

      final otpService = OtpService(
        userRepository: userRepo,
        otpRepository: otpRepo,
        passwordService: passwordService,
        deliveryService: otpDelivery,
        otpTtl: const Duration(minutes: 5),
        maxAttempts: 5,
        clock: fakeClock.call,
      );
      final authService = AuthService(
        userRepository: userRepo,
        profileRepository: profileRepo,
        refreshTokenRepository: refreshRepo,
        passwordService: passwordService,
        jwtService: jwtService,
        otpService: otpService,
        clock: fakeClock.call,
      );
      final roomRepo = InMemoryRoomRepository();
      final memberRepo = InMemoryRoomMemberRepository();
      final invitationRepo = InMemoryRoomInvitationRepository();
      final matchRepo = InMemoryMatchHistoryRepository();
      final moveRepo = InMemoryMoveHistoryRepository();
      final cache = RoomBoardCache(clock: fakeClock.call);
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
        clock: fakeClock.call,
      );
      final matchHistoryService = MatchHistoryService(
        matchHistoryRepository: matchRepo,
        moveHistoryRepository: moveRepo,
        clock: fakeClock.call,
      );
      final roomService = RoomService(
        roomRepository: roomRepo,
        roomMemberRepository: memberRepo,
        roomBoardCache: cache,
        matchHistoryService: matchHistoryService,
        clock: fakeClock.call,
      );
      final invitationService = InvitationService(
        roomRepository: roomRepo,
        roomMemberRepository: memberRepo,
        invitationRepository: invitationRepo,
        userRepository: userRepo,
        roomService: roomService,
        clock: fakeClock.call,
      );
      final clockManager = ClockManager(
        roomBoardCache: cache,
        clock: fakeClock.call,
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
        clock: fakeClock.call,
      );

      handler = createBackendHandler(
        authService: authService,
        boardService: boardService,
        invitationService: invitationService,
        jwtService: jwtService,
        realtimeHub: hub,
      );

      userRepo.seed(
        UserModel(
          id: 'user-active',
          username: 'kythu01',
          email: 'kythu01@example.com',
          passwordHash: passwordService.hashPassword('secret123'),
          status: UserStatus.active,
          createdAt: fakeClock.current.subtract(const Duration(days: 2)),
          activatedAt: fakeClock.current.subtract(const Duration(days: 2)),
          updatedAt: fakeClock.current.subtract(const Duration(days: 2)),
        ),
      );
      profileRepo.seed(
        ProfileModel(
          id: 'profile-1',
          userId: 'user-active',
          displayName: 'Ky Thu 01',
          elo: 1350,
          wins: 10,
          losses: 4,
          draws: 1,
          updatedAt: fakeClock.current,
        ),
      );
      userRepo.seed(
        UserModel(
          id: 'user-deactive',
          username: 'unverified01',
          email: 'unverified01@example.com',
          passwordHash: passwordService.hashPassword('secret123'),
          status: UserStatus.deactive,
          createdAt: fakeClock.current.subtract(const Duration(hours: 2)),
          updatedAt: fakeClock.current.subtract(const Duration(hours: 2)),
        ),
      );
    });

    tearDown(() async {
      await hub.dispose();
    });

    test('hashes password with bcrypt and verifies correctly', () {
      final hash = passwordService.hashPassword('MyPass123!');
      expect(hash, isNot('MyPass123!'));
      expect(passwordService.verifyPassword('MyPass123!', hash), isTrue);
      expect(passwordService.verifyPassword('wrong', hash), isFalse);
    });

    test('rejects login with 403 ACCOUNT_NOT_ACTIVATED for deactive account', () async {
      final response = await handler(
        Request(
          'POST',
          Uri.parse('http://localhost/api/auth/login'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({
            'identifier': 'unverified01',
            'password': 'secret123',
          }),
        ),
      );

      expect(response.statusCode, 403);
      final body = jsonDecode(await response.readAsString()) as Map<String, dynamic>;
      final error = body['error'] as Map<String, dynamic>;
      expect(error['code'], 'ACCOUNT_NOT_ACTIVATED');
    });

    test('logs in active user, rotates refresh token, and revokes on logout', () async {
      final loginResponse = await handler(
        Request(
          'POST',
          Uri.parse('http://localhost/api/auth/login'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({
            'identifier': 'kythu01@example.com',
            'password': 'secret123',
            'deviceInfo': 'Flutter-Windows',
          }),
        ),
      );

      expect(loginResponse.statusCode, 200);
      final loginBody =
          jsonDecode(await loginResponse.readAsString()) as Map<String, dynamic>;
      final accessToken = loginBody['accessToken'] as String;
      final refreshToken = loginBody['refreshToken'] as String;
      expect(loginBody['expiresIn'], 900);
      expect((loginBody['user'] as Map<String, dynamic>)['username'], 'kythu01');
      expect((loginBody['profile'] as Map<String, dynamic>)['elo'], 1350);

      final verifiedUser = jwtService.verifyAccessToken(accessToken);
      expect(verifiedUser.userId, 'user-active');
      expect(verifiedUser.status, UserStatus.active);

      final refreshResponse = await handler(
        Request(
          'POST',
          Uri.parse('http://localhost/api/auth/refresh'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({'refreshToken': refreshToken}),
        ),
      );
      expect(refreshResponse.statusCode, 200);
      final refreshBody =
          jsonDecode(await refreshResponse.readAsString()) as Map<String, dynamic>;
      final rotatedRefresh = refreshBody['refreshToken'] as String;
      expect(rotatedRefresh, isNot(refreshToken));

      final reusedOldRefresh = await handler(
        Request(
          'POST',
          Uri.parse('http://localhost/api/auth/refresh'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({'refreshToken': refreshToken}),
        ),
      );
      expect(reusedOldRefresh.statusCode, 401);
      final reusedBody =
          jsonDecode(await reusedOldRefresh.readAsString()) as Map<String, dynamic>;
      expect(
        (reusedBody['error'] as Map<String, dynamic>)['code'],
        'REFRESH_TOKEN_REVOKED',
      );

      final logoutResponse = await handler(
        Request(
          'POST',
          Uri.parse('http://localhost/api/auth/logout'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({'refreshToken': rotatedRefresh}),
        ),
      );
      expect(logoutResponse.statusCode, 200);

      final refreshAfterLogout = await handler(
        Request(
          'POST',
          Uri.parse('http://localhost/api/auth/refresh'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({'refreshToken': rotatedRefresh}),
        ),
      );
      expect(refreshAfterLogout.statusCode, 401);
      final afterLogoutBody =
          jsonDecode(await refreshAfterLogout.readAsString())
              as Map<String, dynamic>;
      expect(
        (afterLogoutBody['error'] as Map<String, dynamic>)['code'],
        'REFRESH_TOKEN_REVOKED',
      );
    });

    test('MC 47 & MC 48 - enforces 5-min OTP TTL, 5 failed attempts lock, and resets password', () async {
      final forgotRes = await handler(
        Request(
          'POST',
          Uri.parse('http://localhost/api/auth/forgot-password'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({'email': 'kythu01@example.com'}),
        ),
      );
      expect(forgotRes.statusCode, 200);
      expect(otpDelivery.deliveries.length, 1);
      final firstOtp = otpDelivery.deliveries.last.code;

      final wrongCode = firstOtp == '000000' ? '111111' : '000000';
      for (var attempt = 1; attempt <= 4; attempt++) {
        final res = await handler(
          Request(
            'POST',
            Uri.parse('http://localhost/api/auth/verify-otp'),
            headers: {'content-type': 'application/json'},
            body: jsonEncode({'email': 'kythu01@example.com', 'otp': wrongCode}),
          ),
        );
        expect(res.statusCode, 400);
        final err = (jsonDecode(await res.readAsString())
            as Map<String, dynamic>)['error'] as Map<String, dynamic>;
        expect(err['code'], 'OTP_INVALID');
      }

      final fifthWrong = await handler(
        Request(
          'POST',
          Uri.parse('http://localhost/api/auth/verify-otp'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({'email': 'kythu01@example.com', 'otp': wrongCode}),
        ),
      );
      expect(fifthWrong.statusCode, 429);
      expect(
        ((jsonDecode(await fifthWrong.readAsString())
            as Map<String, dynamic>)['error'] as Map<String, dynamic>)['code'],
        'OTP_MAX_ATTEMPTS_EXCEEDED',
      );

      final evenCorrectAfterLock = await handler(
        Request(
          'POST',
          Uri.parse('http://localhost/api/auth/verify-otp'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({'email': 'kythu01@example.com', 'otp': firstOtp}),
        ),
      );
      expect(evenCorrectAfterLock.statusCode, 429);

      fakeClock.advance(const Duration(seconds: 5));
      await handler(
        Request(
          'POST',
          Uri.parse('http://localhost/api/auth/forgot-password'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({'email': 'kythu01@example.com'}),
        ),
      );
      final expiringOtp = otpDelivery.deliveries.last.code;

      fakeClock.advance(const Duration(minutes: 5, seconds: 1));
      final expiredRes = await handler(
        Request(
          'POST',
          Uri.parse('http://localhost/api/auth/verify-otp'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({'email': 'kythu01@example.com', 'otp': expiringOtp}),
        ),
      );
      expect(expiredRes.statusCode, 400);
      expect(
        ((jsonDecode(await expiredRes.readAsString())
            as Map<String, dynamic>)['error'] as Map<String, dynamic>)['code'],
        'OTP_EXPIRED',
      );

      final loginBeforeReset = await handler(
        Request(
          'POST',
          Uri.parse('http://localhost/api/auth/login'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({
            'identifier': 'kythu01',
            'password': 'secret123',
          }),
        ),
      );
      final preResetRefresh = (jsonDecode(await loginBeforeReset.readAsString())
          as Map<String, dynamic>)['refreshToken'] as String;

      fakeClock.advance(const Duration(seconds: 5));
      await handler(
        Request(
          'POST',
          Uri.parse('http://localhost/api/auth/forgot-password'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({'email': 'kythu01@example.com'}),
        ),
      );
      final validOtp = otpDelivery.deliveries.last.code;

      final resetRes = await handler(
        Request(
          'POST',
          Uri.parse('http://localhost/api/auth/reset-password'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({
            'email': 'kythu01@example.com',
            'otp': validOtp,
            'newPassword': 'newSecret456',
          }),
        ),
      );
      expect(resetRes.statusCode, 200);

      final reuseOtpRes = await handler(
        Request(
          'POST',
          Uri.parse('http://localhost/api/auth/verify-otp'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({'email': 'kythu01@example.com', 'otp': validOtp}),
        ),
      );
      expect(reuseOtpRes.statusCode, 400);
      expect(
        ((jsonDecode(await reuseOtpRes.readAsString())
            as Map<String, dynamic>)['error'] as Map<String, dynamic>)['code'],
        'OTP_ALREADY_USED',
      );

      final oldRefreshAfterReset = await handler(
        Request(
          'POST',
          Uri.parse('http://localhost/api/auth/refresh'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({'refreshToken': preResetRefresh}),
        ),
      );
      expect(oldRefreshAfterReset.statusCode, 401);

      final loginNewPass = await handler(
        Request(
          'POST',
          Uri.parse('http://localhost/api/auth/login'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({
            'identifier': 'kythu01',
            'password': 'newSecret456',
          }),
        ),
      );
      expect(loginNewPass.statusCode, 200);
    });
  });

  group('MC 9 - Unactivated Account 24h Cleanup', () {
    test('purges only deactive users older than 24h along with profiles and otps', () async {
      final clock = FakeClock(DateTime.utc(2026, 12, 17, 12, 0, 0));
      final userRepo = InMemoryUserRepository();
      final profileRepo = InMemoryProfileRepository();
      final otpRepo = InMemoryOtpRepository();

      userRepo.seed(
        UserModel(
          id: 'u-old-deactive',
          username: 'stale_user',
          email: 'stale@example.com',
          passwordHash: 'hash',
          status: UserStatus.deactive,
          createdAt: clock.current.subtract(const Duration(hours: 25)),
          updatedAt: clock.current.subtract(const Duration(hours: 25)),
        ),
      );
      profileRepo.seed(
        ProfileModel(
          id: 'p-old',
          userId: 'u-old-deactive',
          displayName: 'Stale',
          updatedAt: clock.current,
        ),
      );
      await otpRepo.create(
        OtpModel(
          id: 'otp-old',
          userId: 'u-old-deactive',
          email: 'stale@example.com',
          codeHash: 'h',
          purpose: OtpPurpose.resetPassword,
          expiresAt: clock.current,
          createdAt: clock.current.subtract(const Duration(hours: 25)),
        ),
      );

      userRepo.seed(
        UserModel(
          id: 'u-fresh-deactive',
          username: 'fresh_user',
          email: 'fresh@example.com',
          passwordHash: 'hash',
          status: UserStatus.deactive,
          createdAt: clock.current.subtract(const Duration(hours: 12)),
          updatedAt: clock.current.subtract(const Duration(hours: 12)),
        ),
      );
      profileRepo.seed(
        ProfileModel(
          id: 'p-fresh',
          userId: 'u-fresh-deactive',
          displayName: 'Fresh',
          updatedAt: clock.current,
        ),
      );

      userRepo.seed(
        UserModel(
          id: 'u-old-active',
          username: 'active_user',
          email: 'active@example.com',
          passwordHash: 'hash',
          status: UserStatus.active,
          createdAt: clock.current.subtract(const Duration(days: 30)),
          activatedAt: clock.current.subtract(const Duration(days: 30)),
          updatedAt: clock.current.subtract(const Duration(days: 30)),
        ),
      );
      profileRepo.seed(
        ProfileModel(
          id: 'p-active',
          userId: 'u-old-active',
          displayName: 'Active',
          updatedAt: clock.current,
        ),
      );

      final cleanupService = UnactivatedAccountCleanupService(
        userRepository: userRepo,
        profileRepository: profileRepo,
        otpRepository: otpRepo,
        accountTtl: const Duration(hours: 24),
        clock: clock.call,
      );

      final result = await cleanupService.purgeExpiredUnactivatedAccounts();
      expect(result.deletedUsers, 1);
      expect(result.deletedProfiles, 1);
      expect(result.deletedOtps, 1);
      expect(await userRepo.findById('u-old-deactive'), isNull);
      expect(await profileRepo.findByUserId('u-old-deactive'), isNull);
      expect(await userRepo.findById('u-fresh-deactive'), isNotNull);
      expect(await userRepo.findById('u-old-active'), isNotNull);
    });
  });
}
