import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../middlewares/auth_middleware.dart';
import '../middlewares/json_response.dart';
import '../services/invitation_service.dart';

class InvitationController {
  final InvitationService invitationService;

  const InvitationController(this.invitationService);

  Router get roomInvitationsRouter {
    final router = Router();
    router.post('/<roomId>/invitations', _sendInvitation);
    return router;
  }

  Router get invitationsRouter {
    final router = Router();
    router.get('/pending', _getPendingInvitations);
    router.post('/<invitationId>/accept', _acceptInvitation);
    router.post('/<invitationId>/reject', _rejectInvitation);
    return router;
  }

  Future<Response> _sendInvitation(Request request, String roomId) async {
    final authUser = requireAuthenticatedUser(request);
    final body = await readJsonBody(request);
    final receiverId = (body['receiverId'] ?? '').toString();

    final invitation = await invitationService.sendInvitation(
      roomId: roomId,
      senderId: authUser.userId,
      receiverId: receiverId,
    );
    return jsonCreated({'invitation': invitation.toJson()});
  }

  Future<Response> _acceptInvitation(
    Request request,
    String invitationId,
  ) async {
    final authUser = requireAuthenticatedUser(request);
    final result = await invitationService.acceptInvitation(
      invitationId: invitationId,
      userId: authUser.userId,
    );
    return jsonOk(result);
  }

  Future<Response> _rejectInvitation(
    Request request,
    String invitationId,
  ) async {
    final authUser = requireAuthenticatedUser(request);
    final invitation = await invitationService.rejectInvitation(
      invitationId: invitationId,
      userId: authUser.userId,
    );
    return jsonOk({'invitation': invitation.toJson()});
  }

  Future<Response> _getPendingInvitations(Request request) async {
    final authUser = requireAuthenticatedUser(request);
    final invitations =
        await invitationService.getPendingInvitations(authUser.userId);
    return jsonOk({
      'invitations': invitations.map((item) => item.toJson()).toList(),
    });
  }
}
