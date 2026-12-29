import 'package:mongo_dart/mongo_dart.dart';

import '../config/database.dart';
import '../models/chess_models.dart';
import '../models/match_history_model.dart';
import '../models/move_history_model.dart';
import 'interfaces.dart';
import 'mongo_codec.dart';

class MongoMatchHistoryRepository implements MatchHistoryRepository {
  final DbCollection _collection;

  MongoMatchHistoryRepository(Db db)
      : _collection = db.collection(CollectionNames.matchHistories);

  @override
  Future<MatchHistoryModel> create(MatchHistoryModel match) async {
    final id = match.id.isEmpty ? ObjectId().oid : match.id;
    await _collection.insertOne({
      '_id': MongoCodec.toMongoId(id),
      'roomId': match.roomId,
      'redPlayerId': match.redPlayerId,
      'blackPlayerId': match.blackPlayerId,
      'initialTimeMs': match.initialTimeMs,
      'result': match.result.value,
      'endReason': match.endReason?.value,
      'startedAt': match.startedAt.toUtc(),
      'endedAt': match.endedAt?.toUtc(),
    });
    return MatchHistoryModel(
      id: id,
      roomId: match.roomId,
      redPlayerId: match.redPlayerId,
      blackPlayerId: match.blackPlayerId,
      initialTimeMs: match.initialTimeMs,
      result: match.result,
      endReason: match.endReason,
      startedAt: match.startedAt.toUtc(),
      endedAt: match.endedAt?.toUtc(),
    );
  }

  @override
  Future<MatchHistoryModel?> findById(String id) async {
    final doc = await _collection.modernFindOne(
      filter: {'_id': MongoCodec.toMongoId(id)},
    );
    return doc == null ? null : _fromDoc(doc);
  }

  @override
  Future<MatchHistoryModel?> findOngoingByRoomId(String roomId) async {
    final doc = await _collection.modernFindOne(
      filter: {
        'roomId': roomId,
        'result': MatchResult.ongoing.value,
      },
      sort: {'startedAt': -1},
    );
    return doc == null ? null : _fromDoc(doc);
  }

  @override
  Future<void> finalizeMatch(
    String matchId, {
    required MatchResult result,
    required MatchEndReason endReason,
    required DateTime endedAt,
    int moveCount = 0,
  }) async {
    // Only the first ending of a match counts (MC-81).
    await _collection.updateOne(
      {
        '_id': MongoCodec.toMongoId(matchId),
        'result': MatchResult.ongoing.value,
      },
      {
        r'$set': {
          'result': result.value,
          'endReason': endReason.value,
          'endedAt': endedAt.toUtc(),
          'moveCount': moveCount,
        },
      },
    );
  }

  MatchHistoryModel _fromDoc(Map<String, dynamic> doc) {
    return MatchHistoryModel(
      id: MongoCodec.fromMongoId(doc['_id']),
      roomId: MongoCodec.fromMongoId(doc['roomId']),
      redPlayerId: MongoCodec.fromMongoId(doc['redPlayerId']),
      blackPlayerId: MongoCodec.fromMongoId(doc['blackPlayerId']),
      initialTimeMs: (doc['initialTimeMs'] as num).toInt(),
      result: MatchResult.fromValue(doc['result'] as String),
      endReason: doc['endReason'] == null
          ? null
          : MatchEndReason.fromValue(doc['endReason'] as String),
      startedAt: MongoCodec.toDateTime(doc['startedAt']),
      moveCount: (doc['moveCount'] as num?)?.toInt() ?? 0,
      endedAt: MongoCodec.toNullableDateTime(doc['endedAt']),
    );
  }
}

class MongoMoveHistoryRepository implements MoveHistoryRepository {
  final DbCollection _collection;

  MongoMoveHistoryRepository(Db db)
      : _collection = db.collection(CollectionNames.moveHistories);

  @override
  Future<MoveHistoryModel> create(MoveHistoryModel move) async {
    final id = move.id.isEmpty ? ObjectId().oid : move.id;
    await _collection.insertOne({
      '_id': MongoCodec.toMongoId(id),
      'matchId': move.matchId,
      'roomId': move.roomId,
      'moveNumber': move.moveNumber,
      'turnSide': move.turnSide.value,
      'pieceType': move.pieceType,
      'fromRow': move.fromRow,
      'fromCol': move.fromCol,
      'toRow': move.toRow,
      'toCol': move.toCol,
      'capturedPiece': move.capturedPiece,
      'isCheck': move.isCheck,
      'isCheckmate': move.isCheckmate,
      'redRemainingMs': move.redRemainingMs,
      'blackRemainingMs': move.blackRemainingMs,
      'elapsedMoveMs': move.elapsedMoveMs,
      'boardSnapshot': move.boardSnapshot,
      'createdAt': move.createdAt.toUtc(),
    });
    return MoveHistoryModel(
      id: id,
      matchId: move.matchId,
      roomId: move.roomId,
      moveNumber: move.moveNumber,
      turnSide: move.turnSide,
      pieceType: move.pieceType,
      fromRow: move.fromRow,
      fromCol: move.fromCol,
      toRow: move.toRow,
      toCol: move.toCol,
      capturedPiece: move.capturedPiece,
      isCheck: move.isCheck,
      isCheckmate: move.isCheckmate,
      redRemainingMs: move.redRemainingMs,
      blackRemainingMs: move.blackRemainingMs,
      elapsedMoveMs: move.elapsedMoveMs,
      boardSnapshot: move.boardSnapshot,
      createdAt: move.createdAt.toUtc(),
    );
  }

  @override
  Future<List<MoveHistoryModel>> findByMatchId(String matchId) async {
    final docs = await _collection.modernFind(
      filter: {'matchId': matchId},
      sort: {'moveNumber': 1},
    ).toList();
    return docs.map(_fromDoc).toList();
  }

  MoveHistoryModel _fromDoc(Map<String, dynamic> doc) {
    return MoveHistoryModel(
      id: MongoCodec.fromMongoId(doc['_id']),
      matchId: MongoCodec.fromMongoId(doc['matchId']),
      roomId: MongoCodec.fromMongoId(doc['roomId']),
      moveNumber: (doc['moveNumber'] as num).toInt(),
      turnSide: ChessSide.fromValue(doc['turnSide'] as String),
      pieceType: doc['pieceType'] as String,
      fromRow: (doc['fromRow'] as num).toInt(),
      fromCol: (doc['fromCol'] as num).toInt(),
      toRow: (doc['toRow'] as num).toInt(),
      toCol: (doc['toCol'] as num).toInt(),
      capturedPiece: MongoCodec.toNullableStringMap(doc['capturedPiece']),
      isCheck: doc['isCheck'] as bool? ?? false,
      isCheckmate: doc['isCheckmate'] as bool? ?? false,
      redRemainingMs: (doc['redRemainingMs'] as num).toInt(),
      blackRemainingMs: (doc['blackRemainingMs'] as num).toInt(),
      elapsedMoveMs: (doc['elapsedMoveMs'] as num).toInt(),
      boardSnapshot: MongoCodec.toStringMap(doc['boardSnapshot']),
      createdAt: MongoCodec.toDateTime(doc['createdAt']),
    );
  }
}
