import 'package:shelf/shelf.dart';
import 'package:shelf_cors_headers/shelf_cors_headers.dart';
import 'package:shelf_router/shelf_router.dart';

import 'controllers/auth_controller.dart';
import 'controllers/board_controller.dart';
import 'controllers/game_controller.dart';
import 'controllers/invitation_controller.dart';
import 'controllers/room_controller.dart';
import 'controllers/users_controller.dart';
import 'hubs/realtime_hub.dart';
import 'middlewares/auth_middleware.dart';
import 'middlewares/error_middleware.dart';
import 'middlewares/json_response.dart';
import 'models/api_error.dart';
import 'services/auth_service.dart';
import 'services/avatar_service.dart';
import 'services/board_service.dart';
import 'services/bot_game_service.dart';
import 'services/call_service.dart';
import 'services/chat_service.dart';
import 'services/invitation_service.dart';
import 'services/jwt_service.dart';
import 'services/match_action_service.dart';
import 'services/profile_service.dart';
import 'services/registration_service.dart';
import 'services/room_service.dart';
import 'web/webrtc_poc_page.dart';

/// Accounts, rooms, chat, calls and computer games.
class FeatureServices {
  final RegistrationService registrationService;
  final ProfileService profileService;
  final AvatarService avatarService;
  final RoomService roomService;
  final MatchActionService matchActions;
  final ChatService chat;
  final CallService calls;
  final BotGameService botGames;

  const FeatureServices({
    required this.registrationService,
    required this.profileService,
    required this.avatarService,
    required this.roomService,
    required this.matchActions,
    required this.chat,
    required this.calls,
    required this.botGames,
  });
}

Handler createBackendHandler({
  required AuthService authService,
  required BoardService boardService,
  required InvitationService invitationService,
  required JwtService jwtService,
  required RealtimeHub realtimeHub,
  FeatureServices? features,
}) {
  final authController =
      AuthController(authService, features?.registrationService);
  final boardController = BoardController(boardService);
  final invitationController = InvitationController(invitationService);

  Handler protect(Handler handler) => const Pipeline()
      .addMiddleware(jwtAuthMiddleware(jwtService))
      .addHandler(handler);

  // One router for everything under /api/rooms.
  final roomsRouter = invitationController.roomInvitationsRouter;
  if (features != null) {
    RoomController(
      roomService: features.roomService,
      hub: realtimeHub,
      matchActions: features.matchActions,
      chat: features.chat,
      calls: features.calls,
    ).addRoutes(roomsRouter);
  }

  final protectedInvitations = const Pipeline()
      .addMiddleware(jwtAuthMiddleware(jwtService))
      .addHandler(invitationController.invitationsRouter.call);

  final router = Router(
    notFoundHandler: (Request request) {
      return jsonResponse(
        404,
        ApiException(
          statusCode: 404,
          code: 'NOT_FOUND',
          message: 'Route ${request.method} /${request.url.path} not found.',
        ).toJson(),
      );
    },
  );

  router.mount('/api/auth', authController.router.call);
  router.mount('/api/boards', boardController.router.call);
  router.mount('/api/rooms', protect(roomsRouter.call));
  router.mount('/api/invitations', protectedInvitations);
  router.get('/ws/hub', realtimeHub.shelfHandler);
  if (features != null) {
    router.mount(
      '/api/users',
      protect(UsersController(features.profileService).router.call),
    );
    router.mount(
      '/api/saved-games',
      protect(SavedGameController(features.matchActions).router.call),
    );
    router.mount(
      '/api/bot-games',
      protect(BotGameController(features.botGames).router.call),
    );
    router.mount(
      '/avatars',
      AvatarController(features.avatarService).router.call,
    );
    router.get('/poc/webrtc.html', webRtcPocPage);
  }

  return const Pipeline()
      .addMiddleware(corsHeaders())
      .addMiddleware(jsonErrorMiddleware())
      .addHandler(router.call);
}
