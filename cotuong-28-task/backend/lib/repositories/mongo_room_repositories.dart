import 'package:mongo_dart/mongo_dart.dart';

import '../config/database.dart';
import '../models/room_invitation_model.dart';
import '../models/room_member_model.dart';
import '../models/room_model.dart';
import 'interfaces.dart';
import 'mongo_codec.dart';

class MongoRoomRepository implements RoomRepository {
  final DbCollection _collection;

  MongoRoomRepository(Db db)
      : _collection = db.collection(CollectionNames.rooms);

  @override
  Future<RoomModel?> findById(String id) async {
    final doc = await _collection.modernFindOne(
      filter: {'_id': MongoCodec.toMongoId(id)},
    );
    return doc == null ? null : _fromDoc(doc);
  }

  @override
  Future<RoomModel?> findByRoomCode(String roomCode) async {
    final doc = await _collection.modernFindOne(
      filter: {'roomCode': roomCode},
    );
    return doc == null ? null : _fromDoc(doc);
  }

  @override
  Future<bool> create(RoomModel room) async {
    try {
      final result = await _collection.insertOne({
        '_id': MongoCodec.toMongoId(room.id),
        'roomCode': room.roomCode,
        'hostUserId': room.hostUserId,
        'status': room.status.value,
        'timeControlSeconds': room.timeControlSeconds,
        'incrementSeconds': room.incrementSeconds,
        'name': room.name,
        'isPrivate': room.isPrivate,
        'passwordHash': room.passwordHash,
        'allowTextChat': room.allowTextChat,
        'allowVideoChat': room.allowVideoChat,
        'createdAt': room.createdAt.toUtc(),
        'lastActivityAt': room.lastActivityAt?.toUtc(),
      });
      return result.isSuccess;
    } on MongoDartError {
      return false;
    }
  }

  @override
  Future<List<RoomModel>> findNotClosed() async {
    final docs = await _collection.modernFind(
      filter: {
        'status': {r'$ne': RoomStatus.closed.value},
      },
    ).toList();
    return docs.map(_fromDoc).toList();
  }

  @override
  Future<void> updateHost(String roomId, String hostUserId) async {
    await _collection.updateOne(
      {'_id': MongoCodec.toMongoId(roomId)},
      {
        r'$set': {'hostUserId': hostUserId},
      },
    );
  }

  @override
  Future<void> touch(String roomId, DateTime activityAt) async {
    await _collection.updateOne(
      {'_id': MongoCodec.toMongoId(roomId)},
      {
        r'$set': {'lastActivityAt': activityAt.toUtc()},
      },
    );
  }

  @override
  Future<void> updateStatus(
    String roomId,
    RoomStatus status, {
    DateTime? startedAt,
    DateTime? endedAt,
    String? winnerSide,
    String? endReason,
  }) async {
    final fields = <String, dynamic>{
      'status': status.value,
    };
    if (startedAt != null) {
      fields['startedAt'] = startedAt.toUtc();
    }
    if (endedAt != null) {
      fields['endedAt'] = endedAt.toUtc();
    }
    if (winnerSide != null) {
      fields['winnerSide'] = winnerSide;
    }
    if (endReason != null) {
      fields['endReason'] = endReason;
    }
    await _collection.updateOne(
      {'_id': MongoCodec.toMongoId(roomId)},
      {r'$set': fields},
    );
  }

  RoomModel _fromDoc(Map<String, dynamic> doc) {
    return RoomModel(
      id: MongoCodec.fromMongoId(doc['_id']),
      roomCode: doc['roomCode'] as String,
      hostUserId: MongoCodec.fromMongoId(doc['hostUserId']),
      status: RoomStatus.fromValue(doc['status'] as String),
      timeControlSeconds: (doc['timeControlSeconds'] as num?)?.toInt() ?? 600,
      incrementSeconds: (doc['incrementSeconds'] as num?)?.toInt() ?? 0,
      winnerSide: doc['winnerSide'] as String?,
      endReason: doc['endReason'] as String?,
      createdAt: MongoCodec.toDateTime(doc['createdAt']),
      startedAt: MongoCodec.toNullableDateTime(doc['startedAt']),
      endedAt: MongoCodec.toNullableDateTime(doc['endedAt']),
      name: doc['name'] as String? ?? '',
      isPrivate: doc['isPrivate'] as bool? ?? false,
      passwordHash: doc['passwordHash'] as String?,
      allowTextChat: doc['allowTextChat'] as bool? ?? true,
      allowVideoChat: doc['allowVideoChat'] as bool? ?? true,
      lastActivityAt: MongoCodec.toNullableDateTime(doc['lastActivityAt']),
    );
  }
}

class MongoRoomMemberRepository implements RoomMemberRepository {
  final DbCollection _collection;

  MongoRoomMemberRepository(Db db)
      : _collection = db.collection(CollectionNames.roomMembers);

  @override
  Future<List<RoomMemberModel>> findByRoomId(String roomId) async {
    final docs = await _collection.modernFind(
      filter: {'roomId': roomId},
      sort: {'joinedAt': 1},
    ).toList();
    return docs.map(_fromDoc).toList();
  }

  @override
  Future<RoomMemberModel?> findByRoomAndUser(
    String roomId,
    String userId,
  ) async {
    final doc = await _collection.modernFindOne(
      filter: {'roomId': roomId, 'userId': userId},
    );
    return doc == null ? null : _fromDoc(doc);
  }

  @override
  Future<List<RoomMemberModel>> findByUserId(String userId) async {
    final docs = await _collection.modernFind(
      filter: {'userId': userId},
    ).toList();
    return docs.map(_fromDoc).toList();
  }

  @override
  Future<RoomMemberModel> upsert(RoomMemberModel member) async {
    final existing = await findByRoomAndUser(member.roomId, member.userId);
    final id = existing?.id ?? (member.id.isEmpty ? ObjectId().oid : member.id);
    await _collection.updateOne(
      {'roomId': member.roomId, 'userId': member.userId},
      {
        r'$set': {
          'role': member.role.value,
          'isReady': member.isReady,
          'connectionStatus': member.connectionStatus.value,
          'disconnectedAt': member.disconnectedAt?.toUtc(),
        },
        r'$setOnInsert': {
          '_id': MongoCodec.toMongoId(id),
          'roomId': member.roomId,
          'userId': member.userId,
          'joinedAt': member.joinedAt.toUtc(),
        },
      },
      upsert: true,
    );
    return RoomMemberModel(
      id: id,
      roomId: member.roomId,
      userId: member.userId,
      role: member.role,
      isReady: member.isReady,
      connectionStatus: member.connectionStatus,
      disconnectedAt: member.disconnectedAt?.toUtc(),
      joinedAt: existing?.joinedAt ?? member.joinedAt.toUtc(),
    );
  }

  @override
  Future<void> remove(String roomId, String userId) async {
    await _collection.deleteOne({'roomId': roomId, 'userId': userId});
  }

  @override
  Future<void> updateReady(String roomId, String userId, bool isReady) async {
    await _collection.updateOne(
      {'roomId': roomId, 'userId': userId},
      {
        r'$set': {'isReady': isReady},
      },
    );
  }

  @override
  Future<void> updateConnectionStatus(
    String roomId,
    String userId,
    ConnectionStatus status, {
    DateTime? disconnectedAt,
  }) async {
    await _collection.updateOne(
      {'roomId': roomId, 'userId': userId},
      {
        r'$set': {
          'connectionStatus': status.value,
          'disconnectedAt':
              status == ConnectionStatus.disconnected
                  ? (disconnectedAt ?? DateTime.now()).toUtc()
                  : null,
        },
      },
    );
  }

  RoomMemberModel _fromDoc(Map<String, dynamic> doc) {
    return RoomMemberModel(
      id: MongoCodec.fromMongoId(doc['_id']),
      roomId: MongoCodec.fromMongoId(doc['roomId']),
      userId: MongoCodec.fromMongoId(doc['userId']),
      role: RoomMemberRole.fromValue(doc['role'] as String),
      isReady: doc['isReady'] as bool? ?? false,
      connectionStatus: ConnectionStatus.fromValue(
        doc['connectionStatus'] as String? ?? 'connected',
      ),
      disconnectedAt: MongoCodec.toNullableDateTime(doc['disconnectedAt']),
      joinedAt: MongoCodec.toDateTime(doc['joinedAt']),
    );
  }
}

class MongoRoomInvitationRepository implements RoomInvitationRepository {
  final DbCollection _collection;

  MongoRoomInvitationRepository(Db db)
      : _collection = db.collection(CollectionNames.roomInvitations);

  @override
  Future<RoomInvitationModel> create(RoomInvitationModel invitation) async {
    final id = invitation.id.isEmpty ? ObjectId().oid : invitation.id;
    await _collection.insertOne({
      '_id': MongoCodec.toMongoId(id),
      'roomId': invitation.roomId,
      'senderId': invitation.senderId,
      'receiverId': invitation.receiverId,
      'status': invitation.status.value,
      'createdAt': invitation.createdAt.toUtc(),
      'respondedAt': invitation.respondedAt?.toUtc(),
    });
    return RoomInvitationModel(
      id: id,
      roomId: invitation.roomId,
      senderId: invitation.senderId,
      receiverId: invitation.receiverId,
      status: invitation.status,
      createdAt: invitation.createdAt.toUtc(),
      respondedAt: invitation.respondedAt?.toUtc(),
    );
  }

  @override
  Future<RoomInvitationModel?> findById(String id) async {
    final doc = await _collection.modernFindOne(
      filter: {'_id': MongoCodec.toMongoId(id)},
    );
    return doc == null ? null : _fromDoc(doc);
  }

  @override
  Future<RoomInvitationModel?> findPendingByRoomAndReceiver(
    String roomId,
    String receiverId,
  ) async {
    final doc = await _collection.modernFindOne(
      filter: {
        'roomId': roomId,
        'receiverId': receiverId,
        'status': InvitationStatus.pending.value,
      },
    );
    return doc == null ? null : _fromDoc(doc);
  }

  @override
  Future<List<RoomInvitationModel>> findPendingByReceiver(
    String receiverId,
  ) async {
    final docs = await _collection.modernFind(
      filter: {
        'receiverId': receiverId,
        'status': InvitationStatus.pending.value,
      },
      sort: {'createdAt': -1},
    ).toList();
    return docs.map(_fromDoc).toList();
  }

  @override
  Future<void> updateStatus(
    String invitationId,
    InvitationStatus status,
    DateTime respondedAt,
  ) async {
    await _collection.updateOne(
      {'_id': MongoCodec.toMongoId(invitationId)},
      {
        r'$set': {
          'status': status.value,
          'respondedAt': respondedAt.toUtc(),
        },
      },
    );
  }

  RoomInvitationModel _fromDoc(Map<String, dynamic> doc) {
    return RoomInvitationModel(
      id: MongoCodec.fromMongoId(doc['_id']),
      roomId: MongoCodec.fromMongoId(doc['roomId']),
      senderId: MongoCodec.fromMongoId(doc['senderId']),
      receiverId: MongoCodec.fromMongoId(doc['receiverId']),
      status: InvitationStatus.fromValue(doc['status'] as String),
      createdAt: MongoCodec.toDateTime(doc['createdAt']),
      respondedAt: MongoCodec.toNullableDateTime(doc['respondedAt']),
    );
  }
}
