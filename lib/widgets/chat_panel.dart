import 'package:material_ui/material_ui.dart';

import '../models/chat_message.dart';
import '../services/realtime_hub.dart';
import '../services/room_controller.dart';
import '../theme/app_theme.dart';

const _quickPhrases = [
  'Chào bạn!',
  'Chúc may mắn!',
  'Nước hay lắm!',
  'Đợi mình chút nhé.',
  'Bạn đi nhanh giúp mình nhé.',
  'Chiếu tướng nè!',
  'Ván hay quá!',
  'Làm ván nữa nhé?',
  'Cảm ơn bạn!',
];

const _emojis = [
  '😀', '😁', '😂', '🤣', '😊', '😍', '😎', '🤔', //
  '😅', '😭', '😡', '😱', '😴', '🥳', '😏', '🙄',
  '👍', '👎', '👏', '🙏', '💪', '🤝', '👋', '✌️',
  '❤️', '🔥', '🎉', '🏆', '💯', '⚡', '⏰', '♟️',
];

enum _Tray { none, emoji, phrases }

/// Khung chat có tiêu đề, thu gọn được; khi thu gọn hiện số tin chưa đọc.
class ChatCard extends StatefulWidget {
  final RoomController room;
  final double height;

  const ChatCard({super.key, required this.room, required this.height});

  @override
  State<ChatCard> createState() => _ChatCardState();
}

class _ChatCardState extends State<ChatCard> {
  bool open = true;
  int seen = 0;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Text(
                'Trò chuyện',
                style: TextStyle(
                  color: AppTheme.gold,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(width: 10),
              if (!open)
                ListenableBuilder(
                  listenable: widget.room,
                  builder: (context, _) {
                    final unread = widget.room.unreadAfter(seen);
                    return Badge(
                      isLabelVisible: unread > 0,
                      label: Text('$unread'),
                    );
                  },
                ),
              const Spacer(),
              TextButton(
                onPressed: () => setState(() {
                  open = !open;
                  seen = widget.room.messages.length;
                }),
                child: Text(open ? 'Thu gọn' : 'Mở chat'),
              ),
            ],
          ),
          if (open)
            SizedBox(
              height: widget.height,
              child: ChatPanel(room: widget.room),
            ),
        ],
      ),
    );
  }
}

/// Nội dung chat dùng chung cho phòng chờ và ván đấu.
class ChatPanel extends StatefulWidget {
  final RoomController room;

  const ChatPanel({super.key, required this.room});

  @override
  State<ChatPanel> createState() => _ChatPanelState();
}

class _ChatPanelState extends State<ChatPanel> {
  static const maxLength = 500;

  final input = TextEditingController();
  final focus = FocusNode();
  final scroll = ScrollController();

  late int count = total;
  late int known = widget.room.messages.length;
  int newCount = 0;
  _Tray tray = _Tray.none;

  int get total => widget.room.messages.length + widget.room.outgoing.length;

  @override
  void initState() {
    super.initState();
    widget.room.addListener(onRoom);
    scroll.addListener(onScroll);
    scrollToEnd(jump: true);
  }

  @override
  void dispose() {
    widget.room.removeListener(onRoom);
    input.dispose();
    focus.dispose();
    scroll.dispose();
    super.dispose();
  }

  bool get nearEnd =>
      !scroll.hasClients ||
      scroll.position.maxScrollExtent - scroll.offset < 60;

  void onScroll() {
    if (newCount > 0 && nearEnd) setState(() => newCount = 0);
  }

  void onRoom() {
    final messages = widget.room.messages;
    if (total > count) {
      // Đang đọc tin cũ thì không kéo xuống, chỉ đếm số tin mới.
      if (nearEnd || widget.room.outgoing.isNotEmpty) {
        scrollToEnd();
      } else {
        newCount += messages
            .skip(known)
            .where((m) => m.sender != widget.room.me)
            .length;
      }
    }
    count = total;
    known = messages.length;
    setState(() {});
  }

  void scrollToEnd({bool jump = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !scroll.hasClients) return;
      final end = scroll.position.maxScrollExtent;
      if (jump) {
        scroll.jumpTo(end);
      } else {
        scroll.animateTo(
          end,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> run(Future<void> Function() action) async {
    try {
      await action();
    } on HubException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  void send() {
    final text = input.text.trim();
    if (text.isEmpty) return;
    input.clear();
    focus.requestFocus();
    // Gửi lỗi thì tin nằm lại trong khung chat kèm nút gửi lại.
    widget.room.sendMessage(text);
  }

  void sendPhrase(String text) {
    setState(() => tray = _Tray.none);
    widget.room.sendMessage(text);
  }

  // Chèn emoji vào đúng chỗ con trỏ
  void insertEmoji(String emoji) {
    final text = input.text;
    final at = input.selection;
    final start = at.isValid ? at.start : text.length;
    final end = at.isValid ? at.end : text.length;
    if (text.length - (end - start) + emoji.length > maxLength) return;
    input.value = TextEditingValue(
      text: text.replaceRange(start, end, emoji),
      selection: TextSelection.collapsed(offset: start + emoji.length),
    );
  }

  void toggle(_Tray value) =>
      setState(() => tray = tray == value ? _Tray.none : value);

  Future<void> confirmRecall(ChatMessage message) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Thu hồi tin nhắn'),
        content: const Text('Tin nhắn sẽ bị thu hồi với cả hai người.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Hủy'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Thu hồi'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await run(() => widget.room.recallMessage(message.id));
    }
  }

  static String timeOf(DateTime at) =>
      '${at.hour.toString().padLeft(2, '0')}:'
      '${at.minute.toString().padLeft(2, '0')}';

  // Giờ và trạng thái gửi dưới tin của mình
  Widget sendStatus(DateTime at, SendStatus status) {
    final (icon, label, color) = switch (status) {
      SendStatus.sending => (Icons.schedule, 'Đang gửi', AppTheme.muted),
      SendStatus.sent => (Icons.done, 'Đã gửi', AppTheme.muted),
      SendStatus.failed => (
        Icons.error_outline,
        'Chưa gửi được',
        AppTheme.danger,
      ),
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            '${timeOf(at)} · $label',
            style: TextStyle(fontSize: 10, color: color),
          ),
        ),
        const SizedBox(width: 3),
        Icon(icon, size: 12, color: color),
      ],
    );
  }

  // Tin đang gửi hoặc gửi lỗi
  Widget outgoingBubble(OutgoingMessage message) {
    final failed = message.status == SendStatus.failed;
    return Row(
      key: ObjectKey(message),
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        if (failed) ...[
          IconButton(
            onPressed: () => widget.room.discardOutgoing(message),
            tooltip: 'Bỏ tin này',
            iconSize: 16,
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.close, color: AppTheme.muted),
          ),
        ],
        Flexible(
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 3),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: const Color(0xFF6B4E2E),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: failed ? AppTheme.danger : Colors.transparent,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(message.text, style: const TextStyle(fontSize: 13)),
                if (failed)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Chưa gửi được · ',
                        style: TextStyle(fontSize: 11, color: AppTheme.danger),
                      ),
                      InkWell(
                        onTap: () => widget.room.resend(message),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(vertical: 4),
                          child: Text(
                            'Gửi lại',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppTheme.gold,
                              fontWeight: FontWeight.bold,
                              decoration: TextDecoration.underline,
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                else
                  sendStatus(message.createdAt, message.status),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget trayPanel() {
    return Container(
      height: 104,
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF241C17),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF67513D)),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(8),
        child: tray == _Tray.emoji
            ? Wrap(
                children: [
                  for (final emoji in _emojis)
                    InkWell(
                      onTap: () => insertEmoji(emoji),
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Text(
                          emoji,
                          style: const TextStyle(fontSize: 20),
                        ),
                      ),
                    ),
                ],
              )
            : Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final text in _quickPhrases)
                    ActionChip(
                      onPressed: () => sendPhrase(text),
                      visualDensity: VisualDensity.compact,
                      label: Text(text, style: const TextStyle(fontSize: 12)),
                    ),
                ],
              ),
      ),
    );
  }

  Widget trayButton(_Tray value, IconData icon, String tooltip, bool online) {
    return IconButton(
      onPressed: online ? () => toggle(value) : null,
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      icon: Icon(
        icon,
        size: 21,
        color: tray == value ? AppTheme.gold : AppTheme.muted,
      ),
    );
  }

  Widget bubble(ChatMessage message) {
    final mine = message.sender == widget.room.me;
    final time = timeOf(message.sentAt);

    return Row(
      key: ValueKey(message.id),
      mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start,
      children: [
        if (mine && !message.recalled)
          IconButton(
            onPressed: () => confirmRecall(message),
            tooltip: 'Thu hồi',
            iconSize: 16,
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.undo, color: AppTheme.muted),
          ),
        Flexible(
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 3),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: message.recalled
                  ? Colors.transparent
                  : mine
                  ? const Color(0xFF6B4E2E)
                  : const Color(0xFF241C17),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: message.recalled
                    ? const Color(0xFF67513D)
                    : Colors.transparent,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  message.recalled ? 'Tin nhắn đã được thu hồi' : message.text,
                  style: TextStyle(
                    fontSize: 13,
                    fontStyle: message.recalled ? FontStyle.italic : null,
                    color: message.recalled ? AppTheme.muted : Colors.white,
                  ),
                ),
                if (mine && !message.recalled)
                  sendStatus(message.sentAt, SendStatus.sent)
                else
                  Text(
                    mine ? time : '${message.sender} · $time',
                    style: const TextStyle(fontSize: 10, color: AppTheme.muted),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final messages = widget.room.messages;
    final online = widget.room.hub.status.value == HubStatus.connected;

    return Column(
      children: [
        Expanded(
          child: Stack(
            children: [
              if (total == 0)
                const Center(
                  child: Text(
                    'Chưa có tin nhắn',
                    style: TextStyle(color: AppTheme.muted),
                  ),
                )
              else
                // Dựng hết danh sách để cuộn xuống cuối luôn chính xác.
                SingleChildScrollView(
                  controller: scroll,
                  child: Column(
                    children: [
                      ...messages.map(bubble),
                      ...widget.room.outgoing.map(outgoingBubble),
                    ],
                  ),
                ),
              if (newCount > 0)
                Positioned(
                  bottom: 4,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: ActionChip(
                      onPressed: scrollToEnd,
                      avatar: const Icon(Icons.arrow_downward, size: 16),
                      label: Text('Tin mới ($newCount)'),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (tray != _Tray.none) trayPanel(),
        Row(
          children: [
            trayButton(
              _Tray.emoji,
              Icons.emoji_emotions_outlined,
              'Emoji',
              online,
            ),
            trayButton(
              _Tray.phrases,
              Icons.quickreply_outlined,
              'Câu chat nhanh',
              online,
            ),
            const SizedBox(width: 4),
            Expanded(
              child: TextField(
                controller: input,
                focusNode: focus,
                enabled: online,
                maxLength: maxLength,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => send(),
                decoration: InputDecoration(
                  hintText: online ? 'Nhập tin nhắn...' : 'Đang kết nối lại...',
                  counterText: '',
                  isDense: true,
                  contentPadding: const EdgeInsets.all(12),
                  // Tin trống thì nút gửi mờ.
                  suffixIcon: ValueListenableBuilder(
                    valueListenable: input,
                    builder: (context, value, _) => IconButton(
                      onPressed: online && value.text.trim().isNotEmpty
                          ? send
                          : null,
                      tooltip: 'Gửi',
                      color: AppTheme.gold,
                      iconSize: 20,
                      icon: const Icon(Icons.send),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 3),
        Align(
          alignment: Alignment.centerRight,
          child: ValueListenableBuilder(
            valueListenable: input,
            builder: (context, value, _) => Text(
              '${value.text.characters.length}/$maxLength',
              style: const TextStyle(color: AppTheme.muted, fontSize: 11),
            ),
          ),
        ),
      ],
    );
  }
}
