import 'package:mongo_dart/mongo_dart.dart';

import 'database.dart';

class IndexInitializer {
  final Db db;

  const IndexInitializer(this.db);

  Future<void> ensureIndexes() async {
    await db.collection(CollectionNames.users).createIndex(
          keys: {'username': 1},
          unique: true,
          name: 'idx_users_username_unique',
        );
    await db.collection(CollectionNames.users).createIndex(
          keys: {'email': 1},
          unique: true,
          name: 'idx_users_email_unique',
        );
    await db.collection(CollectionNames.users).createIndex(
          keys: {'status': 1, 'createdAt': 1},
          name: 'idx_users_status_created_at',
        );

    // Usernames differ by more than letter case. Sparse: older accounts do not
    // have the field.
    await db.collection(CollectionNames.users).createIndex(
          keys: {'usernameLower': 1},
          unique: true,
          sparse: true,
          name: 'idx_users_username_lower_unique',
        );

    await db.collection(CollectionNames.profiles).createIndex(
          keys: {'userId': 1},
          unique: true,
          name: 'idx_profiles_user_id_unique',
        );

    await db.collection(CollectionNames.otps).createIndex(
          keys: {'userId': 1, 'purpose': 1, 'createdAt': -1},
          name: 'idx_otps_user_purpose_created',
        );
    await db.collection(CollectionNames.otps).createIndex(
          keys: {'email': 1, 'purpose': 1, 'createdAt': -1},
          name: 'idx_otps_email_purpose_created',
        );
    await db.collection(CollectionNames.otps).createIndex(
          keys: {'expiresAt': 1},
          name: 'idx_otps_expires_at',
        );

    await db.collection(CollectionNames.refreshTokens).createIndex(
          keys: {'tokenHash': 1},
          unique: true,
          name: 'idx_refresh_tokens_hash_unique',
        );
    await db.collection(CollectionNames.refreshTokens).createIndex(
          keys: {'userId': 1},
          name: 'idx_refresh_tokens_user_id',
        );

    await db.collection(CollectionNames.rooms).createIndex(
          keys: {'roomCode': 1},
          unique: true,
          name: 'idx_rooms_code_unique',
        );
    await db.collection(CollectionNames.rooms).createIndex(
          keys: {'status': 1},
          name: 'idx_rooms_status',
        );

    await db.collection(CollectionNames.roomMembers).createIndex(
          keys: {'roomId': 1, 'userId': 1},
          unique: true,
          name: 'idx_room_members_room_user_unique',
        );
    await db.collection(CollectionNames.roomMembers).createIndex(
          keys: {'userId': 1},
          name: 'idx_room_members_user_id',
        );

    await db.collection(CollectionNames.roomInvitations).createIndex(
          keys: {'receiverId': 1, 'status': 1},
          name: 'idx_room_invitations_receiver_status',
        );
    await db.collection(CollectionNames.roomInvitations).createIndex(
          keys: {'roomId': 1, 'receiverId': 1, 'status': 1},
          name: 'idx_room_invitations_room_receiver_status',
        );

    await db.collection(CollectionNames.matchHistories).createIndex(
          keys: {'roomId': 1, 'startedAt': -1},
          name: 'idx_match_histories_room_started',
        );

    await db.collection(CollectionNames.moveHistories).createIndex(
          keys: {'matchId': 1, 'moveNumber': 1},
          unique: true,
          name: 'idx_move_histories_match_move_unique',
        );
    await db.collection(CollectionNames.moveHistories).createIndex(
          keys: {'roomId': 1},
          name: 'idx_move_histories_room_id',
        );

    await db.collection(CollectionNames.savedGames).createIndex(
          keys: {'redPlayerId': 1, 'savedAt': -1},
          name: 'idx_saved_games_red',
        );
    await db.collection(CollectionNames.savedGames).createIndex(
          keys: {'blackPlayerId': 1, 'savedAt': -1},
          name: 'idx_saved_games_black',
        );
    await db.collection(CollectionNames.chatMessages).createIndex(
          keys: {'roomId': 1, 'seq': -1},
          name: 'idx_chat_messages_room_seq',
        );
    await db.collection(CollectionNames.botGames).createIndex(
          keys: {'userId': 1},
          name: 'idx_bot_games_user',
        );
    await db.collection(CollectionNames.botGames).createIndex(
          keys: {'status': 1},
          name: 'idx_bot_games_status',
        );
  }
}
