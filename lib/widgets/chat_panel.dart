import 'package:material_ui/material_ui.dart';

import '../models/chat_message.dart';
import '../services/realtime_hub.dart';
import '../services/room_controller.dart';
import '../theme/app_theme.dart';

/// Khung chat dùng chung cho phòng chờ và ván đấu.
class ChatPanel extends StatefulWidget {
  final RoomController room;

  const ChatPanel({super.key, required this.room});

  @override
  State<ChatPanel> createState() => _ChatPanelState();
}

class _ChatPanelState extends State<ChatPanel> {
  final input = TextEditingController();
  final focus = FocusNode();
  final scroll = ScrollController();

  late int count = widget.room.messages.length;
  bool hasNew = false;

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
    if (hasNew && nearEnd) setState(() => hasNew = false);
  }

  void onRoom() {
    final messages = widget.room.messages;
    if (messages.length > count) {
      // Đang đọc tin cũ thì không kéo xuống, chỉ báo có tin mới.
      if (nearEnd || messages.last.sender == widget.room.me) {
        scrollToEnd();
      } else {
        hasNew = true;
      }
    }
    count = messages.length;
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

  Future<void> send() async {
    final text = input.text.trim();
    if (text.isEmpty) return;
    input.clear();
    focus.requestFocus();
    await run(() async {
      try {
        await widget.room.sendMessage(text);
      } on HubException {
        // Trả lại nội dung để người dùng không phải gõ lại.
        if (mounted && input.text.isEmpty) input.text = text;
        rethrow;
      }
    });
  }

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

  Widget bubble(ChatMessage message) {
    final mine = message.sender == widget.room.me;
    final time =
        '${message.sentAt.hour.toString().padLeft(2, '0')}:'
        '${message.sentAt.minute.toString().padLeft(2, '0')}';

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
              if (messages.isEmpty)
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
                  child: Column(children: messages.map(bubble).toList()),
                ),
              if (hasNew)
                Positioned(
                  bottom: 4,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: ActionChip(
                      onPressed: scrollToEnd,
                      avatar: const Icon(Icons.arrow_downward, size: 16),
                      label: const Text('Tin nhắn mới'),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: input,
          focusNode: focus,
          enabled: online,
          maxLength: 300,
          textInputAction: TextInputAction.send,
          onSubmitted: (_) => send(),
          decoration: InputDecoration(
            hintText: online ? 'Nhập tin nhắn...' : 'Đang kết nối lại...',
            counterText: '',
            isDense: true,
            contentPadding: const EdgeInsets.all(12),
            suffixIcon: IconButton(
              onPressed: online ? send : null,
              tooltip: 'Gửi',
              icon: const Icon(Icons.send, color: AppTheme.gold, size: 20),
            ),
          ),
        ),
      ],
    );
  }
}
