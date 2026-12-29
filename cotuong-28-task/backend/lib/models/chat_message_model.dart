class ChatMessageModel {
  static const String recalledNotice = 'Tin nhắn đã được thu hồi';

  final String id;

  /// Increases with every message, so it orders and pages the history.
  final int seq;
  final String roomId;
  final String? matchId;
  final String senderId;
  final String senderName;
  final String content;
  final DateTime createdAt;
  final bool recalled;

  const ChatMessageModel({
    required this.id,
    required this.seq,
    required this.roomId,
    required this.senderId,
    required this.senderName,
    required this.content,
    required this.createdAt,
    this.matchId,
    this.recalled = false,
  });

  ChatMessageModel recall() {
    return ChatMessageModel(
      id: id,
      seq: seq,
      roomId: roomId,
      matchId: matchId,
      senderId: senderId,
      senderName: senderName,
      content: content,
      createdAt: createdAt,
      recalled: true,
    );
  }

  /// A recalled message never carries its text.
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'seq': seq,
      'roomId': roomId,
      'matchId': matchId,
      'senderId': senderId,
      'senderName': senderName,
      'content': recalled ? null : content,
      'recalled': recalled,
      if (recalled) 'notice': recalledNotice,
      'createdAt': createdAt.toUtc().toIso8601String(),
    };
  }
}
