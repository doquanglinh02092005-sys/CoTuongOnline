import 'package:uuid/uuid.dart';

import '../models/api_error.dart';
import '../models/room_invitation_model.dart';
import '../models/room_model.dart';
import '../repositories/interfaces.dart';
import 'room_service.dart';

abstract interface class InvitationRealtimeNotifier {
  void notifyInvitationReceived({
    required RoomInvitationModel invitation,
    required RoomModel room,
  });

  void notifyInvitationResponded({
    required RoomInvitationModel invitation,
    required bool accepted,
    RoomSnapshot? updatedRoomSnapshot,
  });
}

class InvitationService {
  final RoomRepository roomRepository;
  final RoomMemberRepository roomMemberRepository;
  final RoomInvitationRepository invitationRepository;
  final UserRepository userRepository;
  final RoomService roomService;
  InvitationRealtimeNotifier? notifier;
  final Uuid _uuid;
  final DateTime Function() _clock;

  InvitationService({
    required this.roomRepository,
    required this.roomMemberRepository,
    required this.invitationRepository,
    required this.userRepository,
    required this.roomService,
    this.notifier,
    Uuid? uuid,
    DateTime Function()? clock,
  })  : _uuid = uuid ?? const Uuid(),
        _clock = clock ?? (() => DateTime.now().toUtc());

  Future<RoomInvitationModel> sendInvitation({
    required String roomId,
    required String senderId,
    required String receiverId,
  }) async {
    final targetReceiverId = receiverId.trim();
    if (targetReceiverId.isEmpty) {
      throw const ApiException(
        statusCode: 400,
        code: 'VALIDATION_ERROR',
        message: 'receiverId is required.',
      );
    }
    if (senderId == targetReceiverId) {
      throw const ApiException(
        statusCode: 400,
        code: 'VALIDATION_ERROR',
        message: 'Cannot invite yourself to a room.',
      );
    }

    final room = await roomRepository.findById(roomId);
    if (room == null) {
      throw const ApiException(
        statusCode: 404,
        code: 'ROOM_NOT_FOUND',
        message: 'Room does not exist.',
      );
    }
    if (!room.status.isSetup) {
      throw const ApiException(
        statusCode: 409,
        code: 'ROOM_INVALID_STATUS',
        message: 'Invitations can only be sent while room is waiting.',
      );
    }

    final members = await roomMemberRepository.findByRoomId(roomId);
    final senderIsMember = members.any((member) => member.userId == senderId) ||
        room.hostUserId == senderId;
    if (!senderIsMember) {
      throw const ApiException(
        statusCode: 403,
        code: 'FORBIDDEN',
        message: 'Only room members can send invitations.',
      );
    }

    final occupiedPlayers =
        members.where((member) => member.role.isPlayer).length;
    if (occupiedPlayers >= 2) {
      throw const ApiException(
        statusCode: 409,
        code: 'ROOM_FULL',
        message: 'Room already has two players.',
      );
    }

    final receiver = await userRepository.findById(targetReceiverId);
    if (receiver == null) {
      throw const ApiException(
        statusCode: 404,
        code: 'ACCOUNT_NOT_FOUND',
        message: 'Invited user does not exist.',
      );
    }

    if (members.any((member) => member.userId == targetReceiverId)) {
      throw const ApiException(
        statusCode: 409,
        code: 'ALREADY_ROOM_MEMBER',
        message: 'User is already in the room.',
      );
    }

    final existingPending =
        await invitationRepository.findPendingByRoomAndReceiver(
      roomId,
      targetReceiverId,
    );
    if (existingPending != null) {
      throw const ApiException(
        statusCode: 409,
        code: 'INVITATION_ALREADY_PENDING',
        message: 'A pending invitation already exists for this user and room.',
      );
    }

    final invitation = await invitationRepository.create(
      RoomInvitationModel(
        id: _uuid.v4(),
        roomId: roomId,
        senderId: senderId,
        receiverId: targetReceiverId,
        status: InvitationStatus.pending,
        createdAt: _clock(),
      ),
    );

    notifier?.notifyInvitationReceived(invitation: invitation, room: room);
    return invitation;
  }

  Future<Map<String, dynamic>> acceptInvitation({
    required String invitationId,
    required String userId,
  }) async {
    final invitation = await invitationRepository.findById(invitationId);
    if (invitation == null) {
      throw const ApiException(
        statusCode: 404,
        code: 'INVITATION_NOT_FOUND',
        message: 'Invitation does not exist.',
      );
    }
    if (invitation.receiverId != userId) {
      throw const ApiException(
        statusCode: 403,
        code: 'INVITATION_FORBIDDEN',
        message: 'Only the invitation receiver can accept it.',
      );
    }
    if (invitation.status != InvitationStatus.pending) {
      throw const ApiException(
        statusCode: 409,
        code: 'INVITATION_NOT_PENDING',
        message: 'Invitation has already been processed.',
      );
    }

    final room = await roomRepository.findById(invitation.roomId);
    if (room == null) {
      throw const ApiException(
        statusCode: 404,
        code: 'ROOM_NOT_FOUND',
        message: 'Associated room no longer exists.',
      );
    }
    if (!room.status.isSetup) {
      final now = _clock();
      await invitationRepository.updateStatus(
        invitation.id,
        InvitationStatus.expired,
        now,
      );
      throw const ApiException(
        statusCode: 409,
        code: 'ROOM_INVALID_STATUS',
        message: 'Room is no longer accepting players.',
      );
    }

    final members = await roomMemberRepository.findByRoomId(room.id);
    final occupiedPlayers =
        members.where((member) => member.role.isPlayer).length;
    final alreadyMember = members.any((member) => member.userId == userId);
    if (!alreadyMember && occupiedPlayers >= 2) {
      throw const ApiException(
        statusCode: 409,
        code: 'ROOM_FULL',
        message: 'Room is already full.',
      );
    }

    // Join first, so a refused join leaves the invitation pending.
    final roomSnapshot = await roomService.joinRoom(
      roomId: room.id,
      userId: userId,
      invited: true,
    );

    final now = _clock();
    await invitationRepository.updateStatus(
      invitation.id,
      InvitationStatus.accepted,
      now,
    );

    final updatedInvitation = invitation.copyWith(
      status: InvitationStatus.accepted,
      respondedAt: now,
    );

    notifier?.notifyInvitationResponded(
      invitation: updatedInvitation,
      accepted: true,
      updatedRoomSnapshot: roomSnapshot,
    );

    return {
      'invitation': updatedInvitation.toJson(),
      'room': roomSnapshot.room.toJson(),
      'members': roomSnapshot.members.map((member) => member.toJson()).toList(),
    };
  }

  Future<RoomInvitationModel> rejectInvitation({
    required String invitationId,
    required String userId,
  }) async {
    final invitation = await invitationRepository.findById(invitationId);
    if (invitation == null) {
      throw const ApiException(
        statusCode: 404,
        code: 'INVITATION_NOT_FOUND',
        message: 'Invitation does not exist.',
      );
    }
    if (invitation.receiverId != userId) {
      throw const ApiException(
        statusCode: 403,
        code: 'INVITATION_FORBIDDEN',
        message: 'Only the invitation receiver can reject it.',
      );
    }
    if (invitation.status != InvitationStatus.pending) {
      throw const ApiException(
        statusCode: 409,
        code: 'INVITATION_NOT_PENDING',
        message: 'Invitation has already been processed.',
      );
    }

    final now = _clock();
    await invitationRepository.updateStatus(
      invitation.id,
      InvitationStatus.rejected,
      now,
    );

    final updatedInvitation = invitation.copyWith(
      status: InvitationStatus.rejected,
      respondedAt: now,
    );

    notifier?.notifyInvitationResponded(
      invitation: updatedInvitation,
      accepted: false,
    );

    return updatedInvitation;
  }

  Future<List<RoomInvitationModel>> getPendingInvitations(String userId) {
    return invitationRepository.findPendingByReceiver(userId);
  }
}
