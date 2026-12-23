import 'package:shelf/shelf.dart';
import 'package:shelf_cors_headers/shelf_cors_headers.dart';
import 'package:shelf_router/shelf_router.dart';

import 'controllers/auth_controller.dart';
import 'controllers/board_controller.dart';
import 'controllers/invitation_controller.dart';
import 'hubs/realtime_hub.dart';
import 'middlewares/auth_middleware.dart';
import 'middlewares/error_middleware.dart';
import 'middlewares/json_response.dart';
import 'models/api_error.dart';
import 'services/auth_service.dart';
import 'services/board_service.dart';
import 'services/invitation_service.dart';
import 'services/jwt_service.dart';

Handler createBackendHandler({
  required AuthService authService,
  required BoardService boardService,
  required InvitationService invitationService,
  required JwtService jwtService,
  required RealtimeHub realtimeHub,
}) {
  final authController = AuthController(authService);
  final boardController = BoardController(boardService);
  final invitationController = InvitationController(invitationService);

  final protectedRoomInvitations = const Pipeline()
      .addMiddleware(jwtAuthMiddleware(jwtService))
      .addHandler(invitationController.roomInvitationsRouter.call);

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
  router.mount('/api/rooms', protectedRoomInvitations);
  router.mount('/api/invitations', protectedInvitations);
  router.get('/ws/hub', realtimeHub.shelfHandler);

  return const Pipeline()
      .addMiddleware(corsHeaders())
      .addMiddleware(jsonErrorMiddleware())
      .addHandler(router.call);
}
