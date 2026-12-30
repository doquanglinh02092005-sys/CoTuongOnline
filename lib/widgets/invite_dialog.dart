import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/room.dart';
import '../theme/app_theme.dart';

/// Lời mời đã nhận, kèm hạn trả lời tính từ lúc nhận.
class PendingInvite {
  final RoomInvite invite;
  final DateTime until;

  PendingInvite(this.invite)
    : until = DateTime.now().add(Duration(seconds: invite.secondsLeft));

  int get secondsLeft =>
      (until.difference(DateTime.now()).inMilliseconds / 1000).ceil();
}

/// Popup lời mời vào phòng: trả true, false, hoặc null khi hết giờ.
class InviteDialog extends StatefulWidget {
  final PendingInvite pending;

  /// Mã các lời mời máy chủ báo đã hết hạn.
  final Stream<String> closed;

  const InviteDialog({super.key, required this.pending, required this.closed});

  @override
  State<InviteDialog> createState() => _InviteDialogState();
}

class _InviteDialogState extends State<InviteDialog> {
  late final Timer timer;
  late final StreamSubscription<String> closed;
  bool done = false;

  RoomInvite get invite => widget.pending.invite;

  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (widget.pending.secondsLeft <= 0) {
        finish(null);
      } else {
        setState(() {});
      }
    });
    closed = widget.closed.listen((id) {
      if (id == invite.id) finish(null);
    });
  }

  @override
  void dispose() {
    timer.cancel();
    closed.cancel();
    super.dispose();
  }

  void finish(bool? answer) {
    if (done) return;
    done = true;
    Navigator.pop(context, answer);
  }

  @override
  Widget build(BuildContext context) {
    final seconds = widget.pending.secondsLeft.clamp(0, 60);
    return PopScope(
      canPop: false,
      child: AlertDialog(
        backgroundColor: AppTheme.surface,
        icon: const Icon(Icons.mail_outline, size: 44, color: AppTheme.gold),
        title: Text('${invite.from} mời bạn vào phòng'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              invite.roomName.isEmpty
                  ? 'Phòng ${invite.roomCode}'
                  : invite.roomName,
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text('Thời gian: ${minutesText(invite.minutes)}'),
            const SizedBox(height: 10),
            Text(
              'Lời mời hết hạn sau $seconds giây',
              style: const TextStyle(color: AppTheme.muted, fontSize: 13),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => finish(false),
            child: const Text('Từ chối'),
          ),
          ElevatedButton(
            onPressed: () => finish(true),
            child: const Text('Chấp nhận'),
          ),
        ],
      ),
    );
  }
}
