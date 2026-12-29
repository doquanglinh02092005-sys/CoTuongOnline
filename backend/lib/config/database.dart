import 'package:mongo_dart/mongo_dart.dart';

class CollectionNames {
  static const String users = 'users';
  static const String profiles = 'profiles';
  static const String otps = 'otps';
  static const String refreshTokens = 'refresh_tokens';
  static const String rooms = 'rooms';
  static const String roomMembers = 'room_members';
  static const String roomInvitations = 'room_invitations';
  static const String matchHistories = 'match_histories';
  static const String moveHistories = 'move_histories';
  static const String savedGames = 'saved_games';
  static const String chatMessages = 'chat_messages';
  static const String botGames = 'bot_games';

  const CollectionNames._();
}

class MongoDatabase {
  final String uri;
  Db? _db;

  MongoDatabase(this.uri);

  Db get db {
    final instance = _db;
    if (instance == null || !instance.isConnected) {
      throw StateError('MongoDatabase is not connected.');
    }
    return instance;
  }

  Future<void> connect() async {
    final database = await Db.create(uri);
    await database.open();
    _db = database;
  }

  Future<void> close() async {
    final instance = _db;
    if (instance != null && instance.isConnected) {
      await instance.close();
    }
    _db = null;
  }

  DbCollection collection(String name) => db.collection(name);
}
