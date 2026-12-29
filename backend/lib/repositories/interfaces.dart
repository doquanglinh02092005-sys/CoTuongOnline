import '../models/bot_game_model.dart';
import '../models/chat_message_model.dart';
import '../models/match_history_model.dart';
import '../models/move_history_model.dart';
import '../models/otp_model.dart';
import '../models/profile_model.dart';
import '../models/refresh_token_model.dart';
import '../models/room_invitation_model.dart';
import '../models/room_member_model.dart';
import '../models/room_model.dart';
import '../models/saved_game_model.dart';
import '../models/user_model.dart';

abstract interface class UserRepository {
  Future<UserModel?> findById(String id);
  Future<UserModel?> findByUsernameOrEmail(String identifier);
  Future<UserModel?> findByEmail(String email);
  Future<UserModel?> findByUsernameIgnoreCase(String username);

  /// Returns false when the username or email is already stored.
  Future<bool> create(UserModel user);
  Future<void> activate(String userId, DateTime activatedAt);
  Future<void> updatePasswordHash(
    String userId,
    String passwordHash,
    DateTime updatedAt,
  );
  Future<List<UserModel>> findDeactivatedBefore(DateTime cutoff);
  Future<int> deleteByIds(List<String> userIds);
}

abstract interface class ProfileRepository {
  Future<ProfileModel?> findByUserId(String userId);
  Future<void> upsert(ProfileModel profile);
  Future<int> deleteByUserIds(List<String> userIds);
}

abstract interface class OtpRepository {
  Future<OtpModel> create(OtpModel otp);
  Future<OtpModel?> findLatestByEmailAndPurpose(
    String email,
    OtpPurpose purpose,
  );
  Future<void> invalidateActiveByUserAndPurpose(
    String userId,
    OtpPurpose purpose,
  );
  Future<void> incrementFailedAttempts(String otpId, {required bool lock});
  Future<void> markUsed(String otpId);
  Future<int> deleteByUserIds(List<String> userIds);
}

abstract interface class RefreshTokenRepository {
  Future<RefreshTokenModel> create(RefreshTokenModel token);
  Future<RefreshTokenModel?> findByTokenHash(String tokenHash);
  Future<void> revokeById(String id, DateTime revokedAt);
  Future<void> revokeByTokenHash(String tokenHash, DateTime revokedAt);
  Future<void> revokeAllByUserId(String userId, DateTime revokedAt);
}

abstract interface class RoomRepository {
  Future<RoomModel?> findById(String id);
  Future<RoomModel?> findByRoomCode(String roomCode);

  /// Returns false when the room code is already taken.
  Future<bool> create(RoomModel room);

  /// Every room that is not closed.
  Future<List<RoomModel>> findNotClosed();
  Future<void> updateHost(String roomId, String hostUserId);
  Future<void> touch(String roomId, DateTime activityAt);
  Future<void> updateStatus(
    String roomId,
    RoomStatus status, {
    DateTime? startedAt,
    DateTime? endedAt,
    String? winnerSide,
    String? endReason,
  });
}

abstract interface class RoomMemberRepository {
  Future<List<RoomMemberModel>> findByRoomId(String roomId);
  Future<RoomMemberModel?> findByRoomAndUser(String roomId, String userId);
  Future<List<RoomMemberModel>> findByUserId(String userId);
  Future<RoomMemberModel> upsert(RoomMemberModel member);
  Future<void> remove(String roomId, String userId);
  Future<void> updateReady(String roomId, String userId, bool isReady);
  Future<void> updateConnectionStatus(
    String roomId,
    String userId,
    ConnectionStatus status, {
    DateTime? disconnectedAt,
  });
}

abstract interface class RoomInvitationRepository {
  Future<RoomInvitationModel> create(RoomInvitationModel invitation);
  Future<RoomInvitationModel?> findById(String id);
  Future<RoomInvitationModel?> findPendingByRoomAndReceiver(
    String roomId,
    String receiverId,
  );
  Future<List<RoomInvitationModel>> findPendingByReceiver(String receiverId);
  Future<void> updateStatus(
    String invitationId,
    InvitationStatus status,
    DateTime respondedAt,
  );
}

abstract interface class MatchHistoryRepository {
  Future<MatchHistoryModel> create(MatchHistoryModel match);
  Future<MatchHistoryModel?> findById(String id);
  Future<MatchHistoryModel?> findOngoingByRoomId(String roomId);
  Future<void> finalizeMatch(
    String matchId, {
    required MatchResult result,
    required MatchEndReason endReason,
    required DateTime endedAt,
    int moveCount = 0,
  });
}

abstract interface class MoveHistoryRepository {
  Future<MoveHistoryModel> create(MoveHistoryModel move);
  Future<List<MoveHistoryModel>> findByMatchId(String matchId);
}

abstract interface class SavedGameRepository {
  Future<SavedGameModel?> findByMatchId(String matchId);

  /// Every stored game in which the user played, hidden ones included.
  Future<List<SavedGameModel>> findByPlayer(String userId);
  Future<void> upsert(SavedGameModel game);
  Future<void> delete(String matchId);
}

abstract interface class ChatRepository {
  Future<void> insert(ChatMessageModel message);
  Future<ChatMessageModel?> findById(String id);
  Future<void> markRecalled(String id);

  /// The newest [limit] messages older than [beforeSeq], oldest first.
  Future<List<ChatMessageModel>> findRecent(
    String roomId, {
    required int limit,
    int? beforeSeq,
  });
}

abstract interface class BotGameRepository {
  Future<BotGameModel?> findById(String id);
  Future<List<BotGameModel>> findByUser(String userId);

  /// Games of every user that are running right now.
  Future<List<BotGameModel>> findActive();
  Future<void> upsert(BotGameModel game);
  Future<void> delete(String id);
}
