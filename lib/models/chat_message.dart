class ChatMessage {
  final String id;
  final String sender;
  final String text;
  final DateTime sentAt;
  final bool recalled;

  const ChatMessage({
    required this.id,
    required this.sender,
    required this.text,
    required this.sentAt,
    this.recalled = false,
  });

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
    id: json['id'] as String,
    sender: json['sender'] as String,
    text: json['text'] as String? ?? '',
    sentAt: DateTime.parse(json['sentAt'] as String).toLocal(),
    recalled: json['recalled'] as bool? ?? false,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'sender': sender,
    'text': recalled ? '' : text,
    'sentAt': sentAt.toUtc().toIso8601String(),
    'recalled': recalled,
  };

  ChatMessage asRecalled() => ChatMessage(
    id: id,
    sender: sender,
    text: '',
    sentAt: sentAt,
    recalled: true,
  );
}

enum SendStatus { sending, sent, failed }

/// Tin mình vừa gửi, chưa nhận lại từ máy chủ.
class OutgoingMessage {
  final String text;
  final DateTime createdAt = DateTime.now();
  SendStatus status = SendStatus.sending;

  OutgoingMessage(this.text);
}
