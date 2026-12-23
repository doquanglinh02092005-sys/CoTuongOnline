import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../demo/demo_client.dart';
import '../models/room.dart';
import '../services/app_config.dart';
import '../services/app_services.dart';
import '../services/realtime_hub.dart';
import '../theme/app_theme.dart';
import '../widgets/call_buttons.dart';
import '../widgets/chat_panel.dart';
import '../widgets/user_avatar.dart';

/// Phòng chờ: chủ phòng, thành viên, nút Sẵn sàng, mời bạn và chat.
class RoomScreen extends StatefulWidget {
  const RoomScreen({super.key});

  @override
  State<RoomScreen> createState() => _RoomScreenState();
}

class _RoomScreenState extends State<RoomScreen> {
  final controller = AppServices.instance.room;
  final friend = TextEditingController();
  String? inviteError;
  String? inviteSent;

  @override
  void dispose() {
    friend.dispose();
    super.dispose();
  }

  void showMessage(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> run(Future<void> Function() action) async {
    try {
      await action();
    } on HubException catch (e) {
      if (mounted) showMessage(e.message);
    }
  }

  Future<void> invite() async {
    final name = friend.text.trim();
    if (name.isEmpty) {
      setState(() => inviteError = 'Nhập tên tài khoản của bạn bè');
      return;
    }
    setState(() {
      inviteError = null;
      inviteSent = null;
    });
    try {
      await controller.invite(name);
      if (!mounted) return;
      friend.clear();
      setState(() => inviteSent = name);
    } on HubException catch (e) {
      if (mounted) setState(() => inviteError = e.message);
    }
  }

  Future<void> leave() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Rời phòng'),
        content: const Text('Bạn có muốn rời khỏi phòng này?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Hủy'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Rời phòng'),
          ),
        ],
      ),
    );
    if (confirmed == true) await controller.leaveRoom();
  }

  Widget card(Widget child) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: AppTheme.border),
    ),
    child: child,
  );

  Widget title(String text) => Text(
    text,
    style: const TextStyle(
      color: AppTheme.gold,
      fontSize: 16,
      fontWeight: FontWeight.bold,
    ),
  );

  Widget memberTile(RoomMember? member) {
    if (member == null) {
      return const ListTile(
        contentPadding: EdgeInsets.zero,
        leading: CircleAvatar(
          backgroundColor: Color(0xFF241C17),
          child: Icon(Icons.person_add_alt, color: AppTheme.muted),
        ),
        title: Text('Đang chờ người chơi...'),
        subtitle: Text('Gửi mã phòng hoặc mời bạn bè'),
      );
    }

    final (status, color) = !member.isOnline
        ? ('Mất kết nối', AppTheme.danger)
        : member.isHost
        ? ('Chủ phòng', AppTheme.gold)
        : member.isReady
        ? ('Sẵn sàng', AppTheme.success)
        : ('Chưa sẵn sàng', AppTheme.muted);

    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: UserAvatar(
        name: member.username,
        radius: 20,
        image: member.username == controller.me
            ? controller.auth.user?.avatar
            : null,
      ),
      title: Text(
        member.username == controller.me
            ? '${member.username} (bạn)'
            : member.username,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(member.isHost ? 'Chủ phòng' : 'Thành viên'),
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color),
        ),
        child: Text(status, style: TextStyle(color: color, fontSize: 12)),
      ),
    );
  }

  Widget actionButton(Room room, RoomMember me) {
    if (me.isHost) {
      return ElevatedButton.icon(
        onPressed: room.allReady ? () => run(controller.startGame) : null,
        icon: const Icon(Icons.play_arrow),
        label: Text(
          !room.isFull
              ? 'CHỜ NGƯỜI CHƠI'
              : room.allReady
              ? 'BẮT ĐẦU'
              : 'CHỜ ĐỐI THỦ SẴN SÀNG',
        ),
      );
    }
    return me.isReady
        ? OutlinedButton.icon(
            onPressed: () => run(() => controller.setReady(false)),
            icon: const Icon(Icons.close),
            label: const Text('HỦY SẴN SÀNG'),
          )
        : ElevatedButton.icon(
            onPressed: () => run(() => controller.setReady(true)),
            icon: const Icon(Icons.check),
            label: const Text('SẴN SÀNG'),
          );
  }

  Widget roomCard(Room room, RoomMember me) {
    final host = room.members.where((m) => m.isHost).firstOrNull;
    final guest = room.members.where((m) => !m.isHost).firstOrNull;

    return card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Mã phòng',
                      style: TextStyle(color: AppTheme.muted, fontSize: 12),
                    ),
                    Text(
                      room.code,
                      style: const TextStyle(
                        fontSize: 30,
                        letterSpacing: 4,
                        color: AppTheme.gold,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      '${room.minutes} phút mỗi bên',
                      style: const TextStyle(
                        color: AppTheme.muted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: room.code));
                  showMessage('Đã sao chép mã phòng');
                },
                tooltip: 'Sao chép mã phòng',
                icon: const Icon(Icons.copy, color: AppTheme.gold),
              ),
              CallButtons(
                call: AppServices.instance.call,
                enabled: room.isFull,
              ),
            ],
          ),
          const Divider(height: 24),
          memberTile(host),
          memberTile(guest),
          const SizedBox(height: 14),
          actionButton(room, me),
          const SizedBox(height: 6),
          TextButton(onPressed: leave, child: const Text('Rời phòng')),
        ],
      ),
    );
  }

  Widget inviteCard() {
    return card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          title('Mời bạn'),
          const SizedBox(height: 12),
          TextField(
            controller: friend,
            onSubmitted: (_) => invite(),
            decoration: InputDecoration(
              hintText: 'Tên tài khoản',
              isDense: true,
              errorText: inviteError,
              helperText: inviteSent == null
                  ? AppConfig.isDemo
                        ? 'Chế độ demo: thử mời ${DemoFriend.username}'
                        : null
                  : 'Đã gửi lời mời tới $inviteSent',
              suffixIcon: IconButton(
                onPressed: invite,
                tooltip: 'Gửi lời mời',
                icon: const Icon(Icons.send, color: AppTheme.gold),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget chatCard() {
    return card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          title('Trò chuyện'),
          const SizedBox(height: 10),
          SizedBox(height: 340, child: ChatPanel(room: controller)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) leave();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            onPressed: leave,
            tooltip: 'Rời phòng',
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          title: const Text('PHÒNG CHỜ'),
        ),
        body: GameBackground(
          child: ListenableBuilder(
            listenable: controller,
            builder: (context, _) {
              final room = controller.room;
              final me = room?.member(controller.me);
              if (room == null || me == null) return const SizedBox();

              final reconnecting =
                  controller.hub.status.value != HubStatus.connected;
              final left = Column(
                children: [
                  roomCard(room, me),
                  if (!room.isFull) ...[
                    const SizedBox(height: 16),
                    inviteCard(),
                  ],
                ],
              );

              return LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: constraints.maxWidth >= 850 ? 960 : 480,
                      ),
                      child: Column(
                        children: [
                          if (reconnecting)
                            const Padding(
                              padding: EdgeInsets.only(bottom: 12),
                              child: Text(
                                'Mất kết nối, đang kết nối lại...',
                                style: TextStyle(color: AppTheme.danger),
                              ),
                            ),
                          if (constraints.maxWidth >= 850)
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(child: left),
                                const SizedBox(width: 20),
                                Expanded(child: chatCard()),
                              ],
                            )
                          else ...[
                            left,
                            const SizedBox(height: 16),
                            chatCard(),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
