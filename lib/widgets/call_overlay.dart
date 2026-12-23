import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';

import '../call/call_controller.dart';
import '../theme/app_theme.dart';
import 'user_avatar.dart';

/// Lớp phủ cuộc gọi nằm trên mọi màn hình: popup cuộc gọi đến và khung video
/// nhỏ kéo được, tự tránh bàn cờ.
class CallOverlay extends StatefulWidget {
  final CallController call;
  final Widget child;

  const CallOverlay({super.key, required this.call, required this.child});

  @override
  State<CallOverlay> createState() => _CallOverlayState();
}

class _CallOverlayState extends State<CallOverlay> {
  static const fullSize = Size(236, 246);
  static const smallSize = Size(206, 48);
  static const gap = 8.0;

  /// Vị trí người dùng muốn; vị trí vẽ ra có thể khác để tránh bàn cờ.
  Offset? wanted;
  bool collapsed = false;
  Offset? dragging;
  Rect? board;

  CallController get call => widget.call;

  Rect? readBoard() {
    final box = call.boardKeys.lastOrNull?.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  /// Bàn cờ có thể đổi chỗ sau khi dựng khung hình (cuộn, đổi màn hình).
  void checkBoard() {
    if (!call.inCall) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || dragging != null) return;
      final next = readBoard();
      if (next != board) setState(() => board = next);
    });
  }

  /// Chỗ gần [from] nhất mà khung [size] không đè lên bàn cờ.
  Offset? place(Offset from, Size size, Rect screen) {
    if (size.width > screen.width || size.height > screen.height) return null;
    Offset clamp(Offset p) => Offset(
      p.dx.clamp(screen.left, screen.right - size.width),
      p.dy.clamp(screen.top, screen.bottom - size.height),
    );

    final start = clamp(from);
    final avoid = board?.inflate(gap);
    if (avoid == null || !avoid.overlaps(start & size)) return start;

    Offset? best;
    for (final p in [
      Offset(avoid.left - size.width, start.dy),
      Offset(avoid.right, start.dy),
      Offset(start.dx, avoid.top - size.height),
      Offset(start.dx, avoid.bottom),
    ]) {
      if (clamp(p) != p) continue;
      if (best == null ||
          (p - start).distanceSquared < (best - start).distanceSquared) {
        best = p;
      }
    }
    return best;
  }

  Widget controlButton({
    required String label,
    required IconData icon,
    required VoidCallback onPressed,
    Color color = AppTheme.gold,
    Color background = const Color(0xFF241C17),
  }) {
    return Semantics(
      label: label,
      button: true,
      child: SizedBox(
        width: 36,
        height: 36,
        child: IconButton(
          onPressed: onPressed,
          padding: EdgeInsets.zero,
          iconSize: 19,
          color: color,
          style: IconButton.styleFrom(backgroundColor: background),
          icon: Icon(icon),
        ),
      ),
    );
  }

  Widget micButton() => controlButton(
    label: call.micOn ? 'Tắt micro' : 'Bật micro',
    icon: call.micOn ? Icons.mic : Icons.mic_off,
    color: call.micOn ? AppTheme.gold : AppTheme.danger,
    onPressed: call.toggleMic,
  );

  Widget cameraButton() => controlButton(
    label: call.camOn ? 'Tắt camera' : 'Bật camera',
    icon: call.camOn ? Icons.videocam : Icons.videocam_off,
    color: call.camOn ? AppTheme.gold : AppTheme.danger,
    onPressed: call.toggleCamera,
  );

  Widget hangUpButton() => controlButton(
    label: 'Kết thúc cuộc gọi',
    icon: Icons.call_end,
    color: Colors.white,
    background: const Color(0xFFB3392C),
    onPressed: call.hangUp,
  );

  Color get statusColor => switch (call.phase) {
    CallPhase.reconnecting => AppTheme.danger,
    CallPhase.connected when call.weakNetwork => Colors.orangeAccent,
    CallPhase.connected => AppTheme.success,
    _ => AppTheme.muted,
  };

  Widget remoteView() {
    final renderer = call.media?.remote;
    final showVideo =
        call.phase == CallPhase.connected && call.peerCamOn && renderer != null;
    return Stack(
      fit: StackFit.expand,
      children: [
        // Luôn giữ RTCVideoView để tiếng vẫn phát khi bên kia tắt camera.
        if (renderer != null)
          RTCVideoView(
            renderer,
            objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
          ),
        if (!showVideo)
          ColoredBox(
            color: const Color(0xFF241C17),
            child: Center(child: UserAvatar(name: call.peer, radius: 16)),
          ),
      ],
    );
  }

  Widget fullPanel() {
    return Column(
      children: [
        SizedBox(
          height: 34,
          child: Row(
            children: [
              const SizedBox(width: 10),
              Icon(Icons.circle, size: 9, color: statusColor),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  call.statusText,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: statusColor),
                ),
              ),
              const Icon(Icons.drag_indicator, size: 16, color: AppTheme.muted),
              controlButton(
                label: 'Thu gọn',
                icon: Icons.close_fullscreen,
                background: Colors.transparent,
                onPressed: () => setState(() => collapsed = true),
              ),
            ],
          ),
        ),
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              remoteView(),
              Positioned(
                left: 6,
                bottom: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 80),
                        child: Text(
                          call.peer,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Icon(
                        call.peerMicOn ? Icons.mic : Icons.mic_off,
                        size: 13,
                        color: call.peerMicOn ? Colors.white : AppTheme.danger,
                      ),
                      const SizedBox(width: 3),
                      Icon(
                        call.peerCamOn ? Icons.videocam : Icons.videocam_off,
                        size: 13,
                        color: call.peerCamOn ? Colors.white : AppTheme.danger,
                      ),
                    ],
                  ),
                ),
              ),
              if (call.camOn && call.media?.local != null)
                Positioned(
                  right: 6,
                  top: 6,
                  width: 64,
                  height: 48,
                  child: DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                      border: Border.all(color: AppTheme.gold),
                    ),
                    child: RTCVideoView(
                      call.media!.local!,
                      mirror: true,
                      objectFit:
                          RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                    ),
                  ),
                ),
            ],
          ),
        ),
        SizedBox(
          height: 50,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              micButton(),
              cameraButton(),
              controlButton(
                label: call.video
                    ? 'Chuyển sang gọi thoại'
                    : 'Chuyển sang video',
                icon: call.video ? Icons.phone_in_talk : Icons.video_call,
                onPressed: call.toggleVideoMode,
              ),
              hangUpButton(),
            ],
          ),
        ),
      ],
    );
  }

  Widget smallPanel(bool canExpand) {
    return Row(
      children: [
        const SizedBox(width: 5),
        ClipOval(child: SizedBox(width: 38, height: 38, child: remoteView())),
        const SizedBox(width: 6),
        Icon(Icons.circle, size: 9, color: statusColor),
        const Spacer(),
        micButton(),
        const SizedBox(width: 3),
        if (canExpand)
          controlButton(
            label: 'Mở rộng',
            icon: Icons.open_in_full,
            onPressed: () => setState(() => collapsed = false),
          )
        else
          cameraButton(),
        const SizedBox(width: 3),
        hangUpButton(),
        const SizedBox(width: 6),
      ],
    );
  }

  Widget pip(Rect screen) {
    final from = dragging ?? wanted ?? screen.topRight;
    final fullAt = place(from, fullSize, screen);
    final small = collapsed || fullAt == null;
    final size = small ? smallSize : fullSize;
    // Màn hình quá chật thì nằm trên thanh tiêu đề, cạnh nút quay lại.
    final at =
        (small ? place(from, smallSize, screen) : fullAt) ??
        Offset(screen.left + 52, screen.top);
    final position = dragging ?? at;

    return Positioned(
      left: position.dx,
      top: position.dy,
      width: size.width,
      height: size.height,
      child: GestureDetector(
        onPanStart: (_) => setState(() => dragging = at),
        onPanUpdate: (d) => setState(() => dragging = dragging! + d.delta),
        onPanEnd: (_) => setState(() {
          wanted = dragging;
          dragging = null;
        }),
        child: Material(
          color: AppTheme.surface,
          elevation: 10,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(small ? 24 : 14),
            side: const BorderSide(color: AppTheme.gold),
          ),
          child: small ? smallPanel(collapsed && fullAt != null) : fullPanel(),
        ),
      ),
    );
  }

  Widget incomingPopup() {
    return Positioned.fill(
      child: ColoredBox(
        color: Colors.black54,
        child: Center(
          child: Material(
            color: AppTheme.surface,
            elevation: 16,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
              side: const BorderSide(color: AppTheme.gold),
            ),
            child: Container(
              width: 300,
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  UserAvatar(name: call.peer, radius: 34),
                  const SizedBox(height: 14),
                  Text(
                    call.peer,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.gold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    call.statusText,
                    style: const TextStyle(color: AppTheme.muted),
                  ),
                  const SizedBox(height: 22),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: call.reject,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppTheme.danger,
                          ),
                          child: const Text('Từ chối'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ElevatedButton(
                          onPressed: call.accept,
                          child: const Text('Chấp nhận'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final screen = media.padding
        .deflateRect(Offset.zero & media.size)
        .deflate(4);
    checkBoard();

    return NotificationListener<ScrollNotification>(
      onNotification: (_) {
        checkBoard();
        return false;
      },
      child: ListenableBuilder(
        listenable: call,
        child: widget.child,
        builder: (context, child) {
          checkBoard();
          return Stack(
            children: [
              Positioned.fill(child: child!),
              if (call.phase == CallPhase.incoming) incomingPopup(),
              if (call.inCall) pip(screen),
            ],
          );
        },
      ),
    );
  }
}
