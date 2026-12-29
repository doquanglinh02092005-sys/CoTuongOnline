import 'package:mongo_dart/mongo_dart.dart';

import '../config/database.dart';
import '../models/otp_model.dart';
import '../models/profile_model.dart';
import '../models/refresh_token_model.dart';
import '../models/user_model.dart';
import 'interfaces.dart';
import 'mongo_codec.dart';

class MongoUserRepository implements UserRepository {
  final DbCollection _collection;

  MongoUserRepository(Db db)
      : _collection = db.collection(CollectionNames.users);

  @override
  Future<UserModel?> findById(String id) async {
    final doc = await _collection.modernFindOne(
      filter: {'_id': MongoCodec.toMongoId(id)},
    );
    return doc == null ? null : _fromDoc(doc);
  }

  @override
  Future<UserModel?> findByUsernameOrEmail(String identifier) async {
    final normalized = identifier.trim();
    final doc = await _collection.modernFindOne(
      filter: {
        r'$or': [
          {'username': normalized},
          {'email': normalized.toLowerCase()},
        ],
      },
    );
    return doc == null ? null : _fromDoc(doc);
  }

  @override
  Future<UserModel?> findByEmail(String email) async {
    final doc = await _collection.modernFindOne(
      filter: {'email': email.trim().toLowerCase()},
    );
    return doc == null ? null : _fromDoc(doc);
  }

  @override
  Future<UserModel?> findByUsernameIgnoreCase(String username) async {
    final escaped = username.trim().replaceAllMapped(
          RegExp(r'[\\^$.*+?()\[\]{}|]'),
          (match) => '\\${match[0]}',
        );
    final doc = await _collection.modernFindOne(
      filter: {
        'username': {r'$regex': '^$escaped\$', r'$options': 'i'},
      },
    );
    return doc == null ? null : _fromDoc(doc);
  }

  @override
  Future<bool> create(UserModel user) async {
    try {
      final result = await _collection.insertOne({
        '_id': MongoCodec.toMongoId(user.id),
        'username': user.username,
        'usernameLower': user.username.toLowerCase(),
        'email': user.email.toLowerCase(),
        'passwordHash': user.passwordHash,
        'status': user.status.value,
        'createdAt': user.createdAt.toUtc(),
        'activatedAt': user.activatedAt?.toUtc(),
        'updatedAt': user.updatedAt.toUtc(),
      });
      return result.isSuccess;
    } on MongoDartError {
      return false;
    }
  }

  @override
  Future<void> activate(String userId, DateTime activatedAt) async {
    await _collection.updateOne(
      {'_id': MongoCodec.toMongoId(userId)},
      {
        r'$set': {
          'status': UserStatus.active.value,
          'activatedAt': activatedAt.toUtc(),
          'updatedAt': activatedAt.toUtc(),
        },
      },
    );
  }

  @override
  Future<void> updatePasswordHash(
    String userId,
    String passwordHash,
    DateTime updatedAt,
  ) async {
    await _collection.updateOne(
      {'_id': MongoCodec.toMongoId(userId)},
      {
        r'$set': {
          'passwordHash': passwordHash,
          'updatedAt': updatedAt.toUtc(),
        },
      },
    );
  }

  @override
  Future<List<UserModel>> findDeactivatedBefore(DateTime cutoff) async {
    final docs = await _collection.modernFind(
      filter: {
        'status': UserStatus.deactive.value,
        'createdAt': {r'$lte': cutoff.toUtc()},
      },
    ).toList();
    return docs.map(_fromDoc).toList();
  }

  @override
  Future<int> deleteByIds(List<String> userIds) async {
    if (userIds.isEmpty) {
      return 0;
    }
    final result = await _collection.deleteMany({
      '_id': {
        r'$in': userIds.map(MongoCodec.toMongoId).toList(),
      },
    });
    return result.nRemoved;
  }

  UserModel _fromDoc(Map<String, dynamic> doc) {
    return UserModel(
      id: MongoCodec.fromMongoId(doc['_id']),
      username: doc['username'] as String,
      email: doc['email'] as String,
      passwordHash: doc['passwordHash'] as String,
      status: UserStatus.fromValue(doc['status'] as String),
      createdAt: MongoCodec.toDateTime(doc['createdAt']),
      activatedAt: MongoCodec.toNullableDateTime(doc['activatedAt']),
      updatedAt: MongoCodec.toDateTime(doc['updatedAt']),
    );
  }
}

class MongoProfileRepository implements ProfileRepository {
  final DbCollection _collection;

  MongoProfileRepository(Db db)
      : _collection = db.collection(CollectionNames.profiles);

  @override
  Future<ProfileModel?> findByUserId(String userId) async {
    final doc = await _collection.modernFindOne(
      filter: {'userId': userId},
    );
    return doc == null ? null : _fromDoc(doc);
  }

  @override
  Future<void> upsert(ProfileModel profile) async {
    await _collection.updateOne(
      {'userId': profile.userId},
      {
        r'$set': {
          'displayName': profile.displayName,
          'avatarUrl': profile.avatarUrl,
          'phone': profile.phone,
          'birthDate': profile.birthDate,
          'gender': profile.gender,
          'elo': profile.elo,
          'wins': profile.wins,
          'losses': profile.losses,
          'draws': profile.draws,
          'updatedAt': profile.updatedAt.toUtc(),
        },
        r'$setOnInsert': {
          '_id': MongoCodec.toMongoId(profile.id),
          'userId': profile.userId,
        },
      },
      upsert: true,
    );
  }

  @override
  Future<int> deleteByUserIds(List<String> userIds) async {
    if (userIds.isEmpty) {
      return 0;
    }
    final result = await _collection.deleteMany({
      'userId': {r'$in': userIds},
    });
    return result.nRemoved;
  }

  ProfileModel _fromDoc(Map<String, dynamic> doc) {
    return ProfileModel(
      id: MongoCodec.fromMongoId(doc['_id']),
      userId: MongoCodec.fromMongoId(doc['userId']),
      displayName: doc['displayName'] as String,
      avatarUrl: doc['avatarUrl'] as String?,
      phone: doc['phone'] as String?,
      birthDate: doc['birthDate'] as String?,
      gender: doc['gender'] as String?,
      elo: (doc['elo'] as num?)?.toInt() ?? 1200,
      wins: (doc['wins'] as num?)?.toInt() ?? 0,
      losses: (doc['losses'] as num?)?.toInt() ?? 0,
      draws: (doc['draws'] as num?)?.toInt() ?? 0,
      updatedAt: MongoCodec.toDateTime(doc['updatedAt']),
    );
  }
}

class MongoOtpRepository implements OtpRepository {
  final DbCollection _collection;

  MongoOtpRepository(Db db) : _collection = db.collection(CollectionNames.otps);

  @override
  Future<OtpModel> create(OtpModel otp) async {
    final id = otp.id.isEmpty ? ObjectId().oid : otp.id;
    await _collection.insertOne({
      '_id': MongoCodec.toMongoId(id),
      'userId': otp.userId,
      'email': otp.email.toLowerCase(),
      'codeHash': otp.codeHash,
      'purpose': otp.purpose.value,
      'failedAttempts': otp.failedAttempts,
      'maxAttempts': otp.maxAttempts,
      'isUsed': otp.isUsed,
      'isLocked': otp.isLocked,
      'expiresAt': otp.expiresAt.toUtc(),
      'createdAt': otp.createdAt.toUtc(),
    });
    return OtpModel(
      id: id,
      userId: otp.userId,
      email: otp.email.toLowerCase(),
      codeHash: otp.codeHash,
      purpose: otp.purpose,
      failedAttempts: otp.failedAttempts,
      maxAttempts: otp.maxAttempts,
      isUsed: otp.isUsed,
      isLocked: otp.isLocked,
      expiresAt: otp.expiresAt.toUtc(),
      createdAt: otp.createdAt.toUtc(),
    );
  }

  @override
  Future<OtpModel?> findLatestByEmailAndPurpose(
    String email,
    OtpPurpose purpose,
  ) async {
    final doc = await _collection.modernFindOne(
      filter: {
        'email': email.trim().toLowerCase(),
        'purpose': purpose.value,
      },
      sort: {'createdAt': -1},
    );
    return doc == null ? null : _fromDoc(doc);
  }

  @override
  Future<void> invalidateActiveByUserAndPurpose(
    String userId,
    OtpPurpose purpose,
  ) async {
    await _collection.updateMany(
      {
        'userId': userId,
        'purpose': purpose.value,
        'isUsed': false,
        'isLocked': false,
      },
      {
        r'$set': {'isLocked': true},
      },
    );
  }

  @override
  Future<void> incrementFailedAttempts(String otpId, {required bool lock}) async {
    final update = <String, dynamic>{
      r'$inc': {'failedAttempts': 1},
    };
    if (lock) {
      update[r'$set'] = {'isLocked': true};
    }
    await _collection.updateOne({'_id': MongoCodec.toMongoId(otpId)}, update);
  }

  @override
  Future<void> markUsed(String otpId) async {
    await _collection.updateOne(
      {'_id': MongoCodec.toMongoId(otpId)},
      {
        r'$set': {'isUsed': true},
      },
    );
  }

  @override
  Future<int> deleteByUserIds(List<String> userIds) async {
    if (userIds.isEmpty) {
      return 0;
    }
    final result = await _collection.deleteMany({
      'userId': {r'$in': userIds},
    });
    return result.nRemoved;
  }

  OtpModel _fromDoc(Map<String, dynamic> doc) {
    return OtpModel(
      id: MongoCodec.fromMongoId(doc['_id']),
      userId: MongoCodec.fromMongoId(doc['userId']),
      email: doc['email'] as String,
      codeHash: doc['codeHash'] as String,
      purpose: OtpPurpose.fromValue(doc['purpose'] as String),
      failedAttempts: (doc['failedAttempts'] as num?)?.toInt() ?? 0,
      maxAttempts: (doc['maxAttempts'] as num?)?.toInt() ?? 5,
      isUsed: doc['isUsed'] as bool? ?? false,
      isLocked: doc['isLocked'] as bool? ?? false,
      expiresAt: MongoCodec.toDateTime(doc['expiresAt']),
      createdAt: MongoCodec.toDateTime(doc['createdAt']),
    );
  }
}

class MongoRefreshTokenRepository implements RefreshTokenRepository {
  final DbCollection _collection;

  MongoRefreshTokenRepository(Db db)
      : _collection = db.collection(CollectionNames.refreshTokens);

  @override
  Future<RefreshTokenModel> create(RefreshTokenModel token) async {
    final id = token.id.isEmpty ? ObjectId().oid : token.id;
    await _collection.insertOne({
      '_id': MongoCodec.toMongoId(id),
      'userId': token.userId,
      'tokenHash': token.tokenHash,
      'deviceInfo': token.deviceInfo,
      'expiresAt': token.expiresAt.toUtc(),
      'revokedAt': token.revokedAt?.toUtc(),
      'createdAt': token.createdAt.toUtc(),
    });
    return RefreshTokenModel(
      id: id,
      userId: token.userId,
      tokenHash: token.tokenHash,
      deviceInfo: token.deviceInfo,
      expiresAt: token.expiresAt.toUtc(),
      revokedAt: token.revokedAt?.toUtc(),
      createdAt: token.createdAt.toUtc(),
    );
  }

  @override
  Future<RefreshTokenModel?> findByTokenHash(String tokenHash) async {
    final doc = await _collection.modernFindOne(
      filter: {'tokenHash': tokenHash},
    );
    return doc == null ? null : _fromDoc(doc);
  }

  @override
  Future<void> revokeById(String id, DateTime revokedAt) async {
    await _collection.updateOne(
      {'_id': MongoCodec.toMongoId(id)},
      {
        r'$set': {'revokedAt': revokedAt.toUtc()},
      },
    );
  }

  @override
  Future<void> revokeByTokenHash(String tokenHash, DateTime revokedAt) async {
    await _collection.updateOne(
      {'tokenHash': tokenHash},
      {
        r'$set': {'revokedAt': revokedAt.toUtc()},
      },
    );
  }

  @override
  Future<void> revokeAllByUserId(String userId, DateTime revokedAt) async {
    await _collection.updateMany(
      {
        'userId': userId,
        'revokedAt': null,
      },
      {
        r'$set': {'revokedAt': revokedAt.toUtc()},
      },
    );
  }

  RefreshTokenModel _fromDoc(Map<String, dynamic> doc) {
    return RefreshTokenModel(
      id: MongoCodec.fromMongoId(doc['_id']),
      userId: MongoCodec.fromMongoId(doc['userId']),
      tokenHash: doc['tokenHash'] as String,
      deviceInfo: doc['deviceInfo'] as String?,
      expiresAt: MongoCodec.toDateTime(doc['expiresAt']),
      revokedAt: MongoCodec.toNullableDateTime(doc['revokedAt']),
      createdAt: MongoCodec.toDateTime(doc['createdAt']),
    );
  }
}
