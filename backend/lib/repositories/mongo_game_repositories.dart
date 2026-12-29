import 'package:mongo_dart/mongo_dart.dart';

import '../config/database.dart';
import '../engine/bot_engine.dart';
import '../models/bot_game_model.dart';
import '../models/chat_message_model.dart';
import '../models/chess_models.dart';
import '../models/saved_game_model.dart';
import 'interfaces.dart';
import 'mongo_codec.dart';

class MongoSavedGameRepository implements SavedGameRepository {
  final DbCollection _collection;

  MongoSavedGameRepository(Db db)
      : _collection = db.collection(CollectionNames.savedGames);

  @override
  Future<SavedGameModel?> findByMatchId(String matchId) async {
    final doc = await _collection.modernFindOne(
      filter: {'_id': matchId},
    );
    return doc == null ? null : _fromDoc(doc);
  }

  @override
  Future<List<SavedGameModel>> findByPlayer(String userId) async {
    final docs = await _collection.modernFind(
      filter: {
        r'$or': [
          {'redPlayerId': userId},
          {'blackPlayerId': userId},
        ],
      },
      sort: {'savedAt': -1},
    ).toList();
    return docs.map(_fromDoc).toList();
  }

  @override
  Future<void> upsert(SavedGameModel game) async {
    await _collection.updateOne(
      {'_id': game.matchId},
      {
        r'$set': {
          'roomId': game.roomId,
          'redPlayerId': game.redPlayerId,
          'blackPlayerId': game.blackPlayerId,
          'status': game.status.name,
          'pieces': game.pieces.map((piece) => piece.toJson()).toList(),
          'activeTurn': game.activeTurn.value,
          'moveCount': game.moveCount,
          'redRemainingMs': game.redRemainingMs,
          'blackRemainingMs': game.blackRemainingMs,
          'initialTimeMs': game.initialTimeMs,
          'incrementMs': game.incrementMs,
          'positions': game.positions,
          'winnerSide': game.winnerSide,
          'endReason': game.endReason,
          'savedAt': game.savedAt.toUtc(),
          'hiddenFor': game.hiddenFor,
        },
      },
      upsert: true,
    );
  }

  @override
  Future<void> delete(String matchId) async {
    await _collection.deleteOne({'_id': matchId});
  }

  SavedGameModel _fromDoc(Map<String, dynamic> doc) {
    return SavedGameModel(
      matchId: MongoCodec.fromMongoId(doc['_id']),
      roomId: doc['roomId'] as String,
      redPlayerId: doc['redPlayerId'] as String,
      blackPlayerId: doc['blackPlayerId'] as String,
      status: SavedGameStatus.fromValue(doc['status'] as String),
      pieces: (doc['pieces'] as List)
          .map((piece) => BoardPiece.fromJson(MongoCodec.toStringMap(piece)))
          .toList(),
      activeTurn: ChessSide.fromValue(doc['activeTurn'] as String),
      moveCount: (doc['moveCount'] as num).toInt(),
      redRemainingMs: (doc['redRemainingMs'] as num).toInt(),
      blackRemainingMs: (doc['blackRemainingMs'] as num).toInt(),
      initialTimeMs: (doc['initialTimeMs'] as num).toInt(),
      incrementMs: (doc['incrementMs'] as num?)?.toInt() ?? 0,
      positions: List<String>.from(doc['positions'] as List? ?? const []),
      winnerSide: doc['winnerSide'] as String?,
      endReason: doc['endReason'] as String?,
      savedAt: MongoCodec.toDateTime(doc['savedAt']),
      hiddenFor: List<String>.from(doc['hiddenFor'] as List? ?? const []),
    );
  }
}

class MongoChatRepository implements ChatRepository {
  final DbCollection _collection;

  MongoChatRepository(Db db)
      : _collection = db.collection(CollectionNames.chatMessages);

  @override
  Future<void> insert(ChatMessageModel message) async {
    await _collection.insertOne({
      '_id': message.id,
      'seq': message.seq,
      'roomId': message.roomId,
      'matchId': message.matchId,
      'senderId': message.senderId,
      'senderName': message.senderName,
      'content': message.content,
      'createdAt': message.createdAt.toUtc(),
      'recalled': message.recalled,
    });
  }

  @override
  Future<ChatMessageModel?> findById(String id) async {
    final doc = await _collection.modernFindOne(filter: {'_id': id});
    return doc == null ? null : _fromDoc(doc);
  }

  @override
  Future<void> markRecalled(String id) async {
    await _collection.updateOne(
      {'_id': id},
      {
        r'$set': {'recalled': true},
      },
    );
  }

  @override
  Future<List<ChatMessageModel>> findRecent(
    String roomId, {
    required int limit,
    int? beforeSeq,
  }) async {
    final docs = await _collection.modernFind(
      filter: {
        'roomId': roomId,
        if (beforeSeq != null) 'seq': {r'$lt': beforeSeq},
      },
      sort: {'seq': -1},
      limit: limit,
    ).toList();
    return docs.reversed.map(_fromDoc).toList();
  }

  ChatMessageModel _fromDoc(Map<String, dynamic> doc) {
    return ChatMessageModel(
      id: MongoCodec.fromMongoId(doc['_id']),
      seq: (doc['seq'] as num).toInt(),
      roomId: doc['roomId'] as String,
      matchId: doc['matchId'] as String?,
      senderId: doc['senderId'] as String,
      senderName: doc['senderName'] as String,
      content: doc['content'] as String,
      createdAt: MongoCodec.toDateTime(doc['createdAt']),
      recalled: doc['recalled'] as bool? ?? false,
    );
  }
}

class MongoBotGameRepository implements BotGameRepository {
  final DbCollection _collection;

  MongoBotGameRepository(Db db)
      : _collection = db.collection(CollectionNames.botGames);

  @override
  Future<BotGameModel?> findById(String id) async {
    final doc = await _collection.modernFindOne(filter: {'_id': id});
    return doc == null ? null : _fromDoc(doc);
  }

  @override
  Future<List<BotGameModel>> findByUser(String userId) async {
    final docs =
        await _collection.modernFind(filter: {'userId': userId}).toList();
    return docs.map(_fromDoc).toList();
  }

  @override
  Future<List<BotGameModel>> findActive() async {
    final docs = await _collection
        .modernFind(filter: {'status': BotGameStatus.active.name}).toList();
    return docs.map(_fromDoc).toList();
  }

  @override
  Future<void> upsert(BotGameModel game) async {
    await _collection.updateOne(
      {'_id': game.id},
      {
        r'$set': {
          'userId': game.userId,
          'level': game.level.name,
          'playerColor': game.playerColor.value,
          'status': game.status.name,
          'moves': game.moves.map((move) => move.toJson()).toList(),
          // Kept so a stored game can be inspected without replaying it.
          'pieces': game.board.pieces.map((piece) => piece.toJson()).toList(),
          'activeTurn': game.activeTurn.value,
          'initialTimeMs': game.initialTimeMs,
          'redRemainingMs': game.redRemainingMs,
          'blackRemainingMs': game.blackRemainingMs,
          'turnStartedAt': game.turnStartedAt?.toUtc(),
          'winnerSide': game.winnerSide,
          'endReason': game.endReason,
          'undosUsed': game.undosUsed,
          'hintsUsed': game.hintsUsed,
          'createdAt': game.createdAt.toUtc(),
          'updatedAt': game.updatedAt.toUtc(),
        },
      },
      upsert: true,
    );
  }

  @override
  Future<void> delete(String id) async {
    await _collection.deleteOne({'_id': id});
  }

  BotGameModel _fromDoc(Map<String, dynamic> doc) {
    return BotGameModel(
      id: MongoCodec.fromMongoId(doc['_id']),
      userId: doc['userId'] as String,
      level: BotLevel.fromValue(doc['level'] as String),
      playerColor: ChessSide.fromValue(doc['playerColor'] as String),
      status: BotGameStatus.fromValue(doc['status'] as String),
      moves: (doc['moves'] as List).map((entry) {
        final move = MongoCodec.toStringMap(entry);
        return ChessMove(
          fromRow: (move['fromRow'] as num).toInt(),
          fromCol: (move['fromCol'] as num).toInt(),
          toRow: (move['toRow'] as num).toInt(),
          toCol: (move['toCol'] as num).toInt(),
        );
      }).toList(),
      initialTimeMs: (doc['initialTimeMs'] as num).toInt(),
      redRemainingMs: (doc['redRemainingMs'] as num).toInt(),
      blackRemainingMs: (doc['blackRemainingMs'] as num).toInt(),
      turnStartedAt: MongoCodec.toNullableDateTime(doc['turnStartedAt']),
      winnerSide: doc['winnerSide'] as String?,
      endReason: doc['endReason'] as String?,
      undosUsed: (doc['undosUsed'] as num?)?.toInt() ?? 0,
      hintsUsed: (doc['hintsUsed'] as num?)?.toInt() ?? 0,
      createdAt: MongoCodec.toDateTime(doc['createdAt']),
      updatedAt: MongoCodec.toDateTime(doc['updatedAt']),
    );
  }
}
