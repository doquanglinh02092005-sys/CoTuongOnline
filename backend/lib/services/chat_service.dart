import 'package:uuid/uuid.dart';

import '../cache/room_board_cache.dart';
import '../hubs/realtime_hub.dart';
import '../models/api_error.dart';
import '../models/chat_message_model.dart';
import '../models/room_member_model.dart';
import '../models/room_model.dart';
import '../repositories/interfaces.dart';
import 'chat_filter.dart';
import 'keyed_lock.dart';

/// Room text chat (MC-103, MC-128 to MC-131).
class ChatService {
  static const int maxLength = 500;
  static const int recentLimit = 100;
  static const int olderLimit = 50;
  static const int rateLimitCount = 5;
  static const Duration rateLimitWindow = Duration(seconds: 5);
  static const Duration recallWindow = Duration(minutes: 5);

  final RealtimeHub hub;
  final RoomRepository roomRepository;
  final RoomMemberRepository roomMemberRepository;
  final UserRepository userRepository;
  final ChatRepository chatRepository;
  final RoomBoardCache roomBoardCache;
  final BannedWordsFilter bannedWords;
  final Uuid _uuid;
  final DateTime Function() _clock;

  final KeyedLock _roomLock = KeyedLock();
  final Map<String, List<DateTime>> _sentAt = {};
  int _lastSeq = 0;

  ChatService({
    required this.hub,
    required this.roomRepository,
    required this.roomMemberRepository,
    required this.userRepository,
    required this.chatRepository,
    required this.roomBoardCache,
    BannedWordsFilter? bannedWords,
    Uuid? uuid,
    DateTime Function()? clock,
  })  : bannedWords = bannedWords ?? BannedWordsFilter(),
        _uuid = uuid ?? const Uuid(),
        _clock = clock ?? (() => DateTime.now().toUtc()) {
    hub.registerEvent('chat:send', (userId, data) async {
      final content = data['content'];
      await send(
        userId: userId,
        roomId: _text(data, 'roomId'),
        content: content is String ? content : '',
      );
    });
    hub.registerEvent('chat:recall', (userId, data) async {
      await recall(userId: userId, messageId: _text(data, 'messageId'));
    });
    hub.registerEvent('chat:history', (userId, data) async {
      final before = data['before'];
      final roomId = _text(data, 'roomId');
      hub.notifyUsers(
        [userId],
        'chat:history',
        await history(
          userId: userId,
          roomId: roomId,
          before: before is int ? before : null,
        ),
      );
    });
    // Entering a room delivers the latest messages.
    hub.roomJoinedListeners.add((userId, roomId) async {
      final room = await roomRepository.findById(roomId);
      if (room != null && room.allowTextChat) {
        hub.notifyUsers(
          [userId],
          'chat:history',
          await history(userId: userId, roomId: roomId),
        );
      }
    });
  }

  Future<ChatMessageModel> send({
    required String userId,
    required String roomId,
    required String content,
  }) async {
    final room = await _requireMember(userId, roomId);
    if (!room.allowTextChat) {
      throw const ApiException(
        statusCode: 403,
        code: 'CHAT_DISABLED',
        message: 'Phòng này đã tắt chat.',
      );
    }
    var text = ChatSanitizer.clean(content);
    if (text.isEmpty) {
      throw const ApiException(
        statusCode: 400,
        code: 'MESSAGE_EMPTY',
        message: 'Tin nhắn đang trống.',
      );
    }
    if (text.runes.length > maxLength) {
      throw const ApiException(
        statusCode: 400,
        code: 'MESSAGE_TOO_LONG',
        message: 'Tin nhắn tối đa $maxLength ký tự.',
      );
    }
    _checkRate(userId);
    text = bannedWords.apply(text);
    final sender = await userRepository.findById(userId);

    return _roomLock.synchronized(roomId, () async {
      final now = _clock();
      final micros = now.microsecondsSinceEpoch;
      _lastSeq = micros > _lastSeq ? micros : _lastSeq + 1;
      final message = ChatMessageModel(
        id: _uuid.v4(),
        seq: _lastSeq,
        roomId: roomId,
        matchId: roomBoardCache.get(roomId)?.matchId,
        senderId: userId,
        senderName: sender?.username ?? userId,
        content: text,
        createdAt: now,
      );
      // Stored before it is delivered.
      await chatRepository.insert(message);
      hub.notifyUsers(
        await _memberIds(roomId),
        'chat:message',
        message.toJson(),
      );
      return message;
    });
  }

  /// The latest 100 messages, or the 50 before the message numbered [before].
  Future<Map<String, dynamic>> history({
    required String userId,
    required String roomId,
    int? before,
  }) async {
    await _requireMember(userId, roomId);
    final limit = before == null ? recentLimit : olderLimit;
    final messages = await chatRepository.findRecent(
      roomId,
      limit: limit + 1,
      beforeSeq: before,
    );
    final hasMore = messages.length > limit;
    return {
      'roomId': roomId,
      'before': before,
      'hasMore': hasMore,
      'messages': messages
          .skip(hasMore ? messages.length - limit : 0)
          .map((message) => message.toJson())
          .toList(),
    };
  }

  /// MC-131. Only the sender, within five minutes.
  Future<void> recall({
    required String userId,
    required String messageId,
  }) async {
    final message = await chatRepository.findById(messageId);
    if (message == null) {
      throw const ApiException(
        statusCode: 404,
        code: 'MESSAGE_NOT_FOUND',
        message: 'Không tìm thấy tin nhắn.',
      );
    }
    await _requireMember(userId, message.roomId);
    if (message.senderId != userId) {
      throw const ApiException(
        statusCode: 403,
        code: 'RECALL_NOT_OWNER',
        message: 'Chỉ người gửi mới thu hồi được tin nhắn.',
      );
    }
    if (_clock().difference(message.createdAt) > recallWindow) {
      throw const ApiException(
        statusCode: 409,
        code: 'RECALL_EXPIRED',
        message: 'Đã quá 5 phút, không thu hồi được tin nhắn.',
      );
    }
    await chatRepository.markRecalled(messageId);
    hub.notifyUsers(await _memberIds(message.roomId), 'chat:recalled', {
      'roomId': message.roomId,
      'messageId': messageId,
      'notice': ChatMessageModel.recalledNotice,
    });
  }

  void _checkRate(String userId) {
    final now = _clock();
    final recent = _sentAt.putIfAbsent(userId, () => [])
      ..removeWhere((time) => now.difference(time) >= rateLimitWindow);
    if (recent.length >= rateLimitCount) {
      throw const ApiException(
        statusCode: 429,
        code: 'CHAT_RATE_LIMITED',
        message: 'Bạn gửi nhanh quá, đợi chút nhé',
      );
    }
    recent.add(now);
  }

  Future<RoomModel> _requireMember(String userId, String roomId) async {
    final room = await roomRepository.findById(roomId);
    final RoomMemberModel? member = room == null
        ? null
        : await roomMemberRepository.findByRoomAndUser(roomId, userId);
    if (room == null || member == null) {
      throw const ApiException(
        statusCode: 403,
        code: 'NOT_IN_ROOM',
        message: 'Bạn không ở trong phòng này.',
      );
    }
    return room;
  }

  Future<List<String>> _memberIds(String roomId) async {
    final members = await roomMemberRepository.findByRoomId(roomId);
    return members.map((member) => member.userId).toList();
  }

  static String _text(Map<String, dynamic> data, String key) {
    final value = data[key];
    if (value is! String || value.isEmpty) {
      throw ApiException(
        statusCode: 400,
        code: 'VALIDATION_ERROR',
        message: '$key is required.',
      );
    }
    return value;
  }
}
