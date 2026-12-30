import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';

import '../call/call_controller.dart';
import '../theme/app_theme.dart';
import 'user_avatar.dart';

/// Lớp phủ cuộc gọi nằm trên mọi màn hình: popup cuộc gọi đến, khung video kéo
/// được và thông báo. Tất cả tự tránh bàn cờ và đồng hồ.
class CallOverlay extends StatefulWidget {
  /// Từ bề rộng này khung cuộc gọi có cột riêng bên phải bàn cờ.
  static const wideScreen = 1280.0;
  static const columnWidth = 304.0;

  final CallController call;
  final Widget child;

  const CallOverlay({super.key, required this.call, required this.child});

  @override
  State<CallOverlay> createState() => _CallOverlayState();
}

/// Khung cuộc gọi có bốn cỡ, chọn theo chỗ trống còn lại.
enum _PanelKind { large, medium, bar, bubble }

class _CallOverlayState extends State<CallOverlay> {
  static const gap = 8.0;
  static const blue = Color(0xFF2B4F87);
  static const red = Color(0xFFA93226);
  static const offBackground = Color(0xFFFAE9E8);

  /// Vị trí người dùng muốn; vị trí vẽ ra có thể khác để tránh bàn cờ.
  Offset? wanted;
  Offset? dragging;
  bool collapsed = false;

  /// Bàn cờ và đồng hồ đang hiển thị.
  List<Rect> obstacles = const [];

  CallNotice? notice;
  Timer? noticeTimer;
  Timer? watchTimer;
  CallPhase lastPhase = CallPhase.idle;
  late final StreamSubscription<CallNotice> subscription;

  CallController get call => widget.call;
  bool get visible => call.phase != CallPhase.idle || notice != null;

  @override
  void initState() {
    super.initState();
    subscription = call.notices.listen(showNotice);
    call.addListener(onCall);
  }

  @override
  void dispose() {
    subscription.cancel();
    call.removeListener(onCall);
    noticeTimer?.cancel();
    watchTimer?.cancel();
    super.dispose();
  }

  void onCall() {
    if (lastPhase == CallPhase.idle && call.phase != CallPhase.idle) {
      collapsed = false;
      if (notice != null) closeNotice();
    }
    lastPhase = call.phase;
    watchObstacles();
  }

  void showNotice(CallNotice value) {
    noticeTimer?.cancel();
    if (!value.sticky) {
      noticeTimer = Timer(const Duration(seconds: 6), closeNotice);
    }
    setState(() => notice = value);
    watchObstacles();
  }

  void closeNotice() {
    noticeTimer?.cancel();
    setState(() => notice = null);
    watchObstacles();
  }

  // ------------------------------------------------------------------- Vị trí

  /// Bàn cờ có thể đổi chỗ bất cứ lúc nào (cuộn, hiện dải báo mất mạng), nên
  /// đo lại đều đặn trong lúc đang có gì đó đè lên màn hình.
  void watchObstacles() {
    if (!visible) {
      watchTimer?.cancel();
      watchTimer = null;
      return;
    }
    watchTimer ??= Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => measure(),
    );
  }

  void measureAfterFrame() {
    if (!visible) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => measure());
  }

  void measure() {
    if (!mounted || dragging != null) return;
    final next = <Rect>[];
    for (final key in call.avoidAreas.lastOrNull ?? const <GlobalKey>[]) {
      final box = key.currentContext?.findRenderObject();
      if (box is RenderBox && box.attached && box.hasSize) {
        next.add(box.localToGlobal(Offset.zero) & box.size);
      }
    }
    if (!listEquals(next, obstacles)) setState(() => obstacles = next);
  }

  /// Chỗ gần [from] nhất mà khung [size] không đè lên vùng nào trong [avoid].
  Offset? place(Offset from, Size size, Rect screen, List<Rect> avoid) {
    if (size.width > screen.width || size.height > screen.height) return null;
    final maxX = screen.right - size.width;
    final maxY = screen.bottom - size.height;
    final start = Offset(
      from.dx.clamp(screen.left, maxX),
      from.dy.clamp(screen.top, maxY),
    );
    final areas = [for (final r in avoid) r.inflate(gap)];
    bool free(Offset p) => !areas.any((r) => r.overlaps(p & size));
    if (free(start)) return start;

    final xs = {
      start.dx,
      for (final r in areas) ...[r.left - size.width, r.right],
    }.where((x) => x >= screen.left && x <= maxX);
    final ys = {
      start.dy,
      for (final r in areas) ...[r.top - size.height, r.bottom],
    }.where((y) => y >= screen.top && y <= maxY);

    Offset? best;
    for (final x in xs) {
      for (final y in ys) {
        final p = Offset(x, y);
        if (free(p) &&
            (best == null ||
                (p - start).distanceSquared < (best - start).distanceSquared)) {
          best = p;
        }
      }
    }
    return best;
  }

  bool isWide(Rect screen) => screen.width + 8 >= CallOverlay.wideScreen;

  /// Góc trên bên phải, dưới thanh tiêu đề.
  Offset corner(Rect screen) => screen.topRight + const Offset(0, 64);

  /// Màn hình quá chật thì nằm trên thanh tiêu đề, cạnh nút quay lại.
  Offset titleBar(Rect screen) => screen.topLeft + const Offset(52, 0);

  double barWidth(Rect screen) => (screen.width - 52).clamp(0, 264);

  Size sizeOf(_PanelKind kind, Rect screen) => switch (kind) {
    _PanelKind.large => Size(288, call.video ? 432 : 290),
    _PanelKind.medium => const Size(236, 220),
    _PanelKind.bar => Size(barWidth(screen), 48),
    _PanelKind.bubble => const Size(56, 56),
  };

  // ------------------------------------------------------------- Nút điều khiển

  Widget iconControl({
    required String label,
    required IconData icon,
    required VoidCallback onPressed,
    Color color = AppTheme.gold,
    Color background = const Color(0xFF241C17),
    double size = 36,
  }) {
    return Semantics(
      container: true,
      label: label,
      button: true,
      child: SizedBox(
        width: size,
        height: size,
        child: IconButton(
          onPressed: onPressed,
          padding: EdgeInsets.zero,
          iconSize: 19,
          color: color,
          style: IconButton.styleFrom(
            backgroundColor: background,
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          icon: Icon(icon),
        ),
      ),
    );
  }

  Widget micIcon({double size = 36}) => iconControl(
    label: call.micOn ? 'Tắt micro' : 'Bật micro',
    icon: call.micOn ? Icons.mic : Icons.mic_off,
    color: call.micOn ? AppTheme.gold : red,
    background: call.micOn ? const Color(0xFF241C17) : offBackground,
    onPressed: call.toggleMic,
    size: size,
  );

  Widget cameraIcon({double size = 36}) => iconControl(
    label: call.camOn ? 'Tắt camera' : 'Bật camera',
    icon: call.camOn ? Icons.videocam : Icons.videocam_off,
    color: call.camOn ? AppTheme.gold : red,
    background: call.camOn ? const Color(0xFF241C17) : offBackground,
    onPressed: call.toggleCamera,
    size: size,
  );

  String get modeLabel =>
      call.video ? 'Chuyển sang gọi thoại' : 'Chuyển sang gọi video';

  Widget modeIcon({double size = 36}) => iconControl(
    label: modeLabel,
    icon: call.video ? Icons.phone_in_talk : Icons.video_call,
    onPressed: call.toggleVideoMode,
    size: size,
  );

  Widget hangUpIcon({double size = 36}) => iconControl(
    label: 'Kết thúc cuộc gọi',
    icon: Icons.call_end,
    color: Colors.white,
    background: red,
    onPressed: call.hangUp,
    size: size,
  );

  Widget textControl({
    required String label,
    required VoidCallback onPressed,
    IconData? icon,
    Color foreground = AppTheme.gold,
    Color? background,
    Color border = AppTheme.gold,
  }) {
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        foregroundColor: foreground,
        backgroundColor: background,
        side: BorderSide(color: border),
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 17),
              const SizedBox(width: 5),
            ],
            Text(
              label,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
            ),
          ],
        ),
      ),
    );
  }

  Widget toggleControl(
    String name,
    bool on,
    IconData onIcon,
    IconData offIcon,
    VoidCallback onPressed,
  ) => textControl(
    label: on ? name : '$name đang tắt',
    icon: on ? onIcon : offIcon,
    foreground: on ? AppTheme.gold : red,
    background: on ? null : offBackground,
    border: on ? AppTheme.gold : red,
    onPressed: onPressed,
  );

  Widget solidControl(String label, Color color, VoidCallback onPressed) =>
      textControl(
        label: label,
        foreground: Colors.white,
        background: color,
        border: color,
        onPressed: onPressed,
      );

  // ---------------------------------------------------------------- Khung video

  Widget frameLabel(String text) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 150),
    child: Text(
      text,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        fontSize: 13,
        color: Colors.white,
        shadows: [Shadow(blurRadius: 4)],
      ),
    ),
  );

  Widget offIcon(IconData icon, String label) => Container(
    margin: const EdgeInsets.only(right: 4),
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: Colors.black54,
      borderRadius: BorderRadius.circular(6),
    ),
    child: Icon(icon, size: 16, color: Colors.white, semanticLabel: label),
  );

  /// Hình của đối thủ. Luôn giữ RTCVideoView để tiếng vẫn phát khi không có
  /// hình.
  Widget remoteVideo({required Widget placeholder}) {
    final renderer = call.media?.remote;
    final showVideo =
        call.phase == CallPhase.connected &&
        call.video &&
        call.peerCamOn &&
        renderer != null;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (renderer != null)
          RTCVideoView(
            renderer,
            objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
          ),
        if (!showVideo) placeholder,
      ],
    );
  }

  Widget statusLine({double fontSize = 14}) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (call.phase == CallPhase.reconnecting) ...[
          Icon(Icons.sync, size: fontSize + 3, color: Colors.white),
          const SizedBox(width: 5),
        ],
        Text(
          call.statusText,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
      ],
    ),
  );

  Widget remoteFrame({Widget? inset}) {
    final connected = call.phase == CallPhase.connected;
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Stack(
        fit: StackFit.expand,
        children: [
          remoteVideo(
            placeholder: ColoredBox(
              color: call.phase == CallPhase.reconnecting
                  ? const Color(0xFF3F4B58)
                  : const Color(0xFF55606C),
              child: Center(
                child: connected
                    ? UserAvatar(name: call.peer, radius: 24)
                    : Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: statusLine(),
                      ),
              ),
            ),
          ),
          Positioned(left: 8, top: 7, child: frameLabel(call.peer)),
          if (connected && call.weakNetwork)
            const Positioned(
              right: 7,
              top: 6,
              child: Icon(
                Icons.signal_cellular_connected_no_internet_4_bar,
                size: 20,
                color: Colors.orangeAccent,
                semanticLabel: 'Mạng yếu',
              ),
            ),
          if (connected)
            Positioned(
              left: 7,
              bottom: 7,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!call.peerMicOn)
                    offIcon(Icons.mic_off, '${call.peer} đang tắt micro'),
                  if (call.video && !call.peerCamOn)
                    offIcon(Icons.videocam_off, '${call.peer} đang tắt camera'),
                ],
              ),
            ),
          ?inset,
        ],
      ),
    );
  }

  Widget myVideo() {
    final renderer = call.media?.local;
    if (!call.camOn || renderer == null) {
      return ColoredBox(
        color: const Color(0xFF7D8792),
        child: Center(
          child: Icon(
            call.camOn ? Icons.person : Icons.videocam_off,
            color: Colors.white70,
          ),
        ),
      );
    }
    return RTCVideoView(
      renderer,
      mirror: true,
      objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
    );
  }

  void collapse() => setState(() => collapsed = true);

  Widget collapseButton() => TextButton.icon(
    onPressed: collapse,
    style: TextButton.styleFrom(
      foregroundColor: AppTheme.muted,
      minimumSize: const Size(0, 30),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    icon: const Icon(Icons.close_fullscreen, size: 15),
    label: const Text('thu gọn', style: TextStyle(fontSize: 13)),
  );

  Widget largePanel() {
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: remoteFrame()),
          if (call.video) ...[
            const SizedBox(height: 6),
            SizedBox(
              height: 104,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    myVideo(),
                    Positioned(left: 8, top: 7, child: frameLabel('Bạn')),
                  ],
                ),
              ),
            ),
          ],
          SizedBox(
            height: 34,
            child: Row(
              children: [
                const Icon(
                  Icons.drag_indicator,
                  size: 17,
                  color: AppTheme.muted,
                ),
                const Spacer(),
                collapseButton(),
              ],
            ),
          ),
          Row(
            children: [
              Expanded(
                child: toggleControl(
                  'Micro',
                  call.micOn,
                  Icons.mic,
                  Icons.mic_off,
                  call.toggleMic,
                ),
              ),
              if (call.video) ...[
                const SizedBox(width: 6),
                Expanded(
                  child: toggleControl(
                    'Camera',
                    call.camOn,
                    Icons.videocam,
                    Icons.videocam_off,
                    call.toggleCamera,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                flex: 9,
                child: textControl(
                  label: modeLabel,
                  icon: Icons.sync_alt,
                  onPressed: call.toggleVideoMode,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                flex: 4,
                child: solidControl('Kết thúc', red, call.hangUp),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget mediumPanel() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 0, 6, 0),
      child: Column(
        children: [
          SizedBox(
            height: 34,
            child: Row(
              children: [
                const Icon(
                  Icons.drag_indicator,
                  size: 17,
                  color: AppTheme.muted,
                ),
                const Spacer(),
                collapseButton(),
              ],
            ),
          ),
          Expanded(
            child: remoteFrame(
              inset: call.video && call.camOn && call.media?.local != null
                  ? Positioned(
                      right: 6,
                      bottom: 6,
                      width: 68,
                      height: 51,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: myVideo(),
                      ),
                    )
                  : null,
            ),
          ),
          SizedBox(
            height: 50,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                micIcon(),
                if (call.video) cameraIcon(),
                modeIcon(),
                hangUpIcon(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Thanh ngang cho màn hình hẹp, không còn chỗ cho khung video.
  Widget barPanel() {
    final connected = call.phase == CallPhase.connected;
    final warnings = [
      if (call.weakNetwork)
        (Icons.signal_cellular_connected_no_internet_4_bar, 'Mạng yếu'),
      if (!call.peerMicOn) (Icons.mic_off, '${call.peer} đang tắt micro'),
      if (call.video && !call.peerCamOn)
        (Icons.videocam_off, '${call.peer} đang tắt camera'),
    ];
    return Row(
      children: [
        const SizedBox(width: 5),
        ClipOval(
          child: SizedBox(
            width: 38,
            height: 38,
            child: remoteVideo(
              placeholder: Center(
                child: UserAvatar(name: call.peer, radius: 19),
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        if (connected) ...[
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                children: [
                  for (final (icon, label) in warnings)
                    Icon(
                      icon,
                      size: 15,
                      color: Colors.orangeAccent,
                      semanticLabel: label,
                    ),
                ],
              ),
            ),
          ),
          micIcon(size: 32),
          const SizedBox(width: 3),
          if (call.video) ...[cameraIcon(size: 32), const SizedBox(width: 3)],
          modeIcon(size: 32),
          const SizedBox(width: 3),
          iconControl(
            label: 'Thu gọn',
            icon: Icons.close_fullscreen,
            onPressed: collapse,
            size: 32,
          ),
          const SizedBox(width: 3),
        ] else
          Expanded(child: statusLine(fontSize: 13)),
        hangUpIcon(size: 32),
        const SizedBox(width: 7),
      ],
    );
  }

  /// Nút tròn khi thu gọn.
  Widget bubble() {
    final warning =
        call.phase == CallPhase.reconnecting ||
        (call.phase == CallPhase.connected && call.weakNetwork);
    return Semantics(
      container: true,
      label: 'Mở lại khung cuộc gọi',
      button: true,
      child: InkWell(
        onTap: () => setState(() => collapsed = false),
        child: remoteVideo(placeholder: const SizedBox()).withCover(
          ColoredBox(
            color: warning ? red : blue,
            child: Icon(
              call.phase == CallPhase.reconnecting
                  ? Icons.sync
                  : call.video
                  ? Icons.videocam
                  : Icons.call,
              color: Colors.white,
              size: 26,
            ),
          ),
        ),
      ),
    );
  }

  /// Cỡ lớn nhất còn đặt được mà không che bàn cờ, đồng hồ.
  (_PanelKind, Rect) choosePanel(Rect screen) {
    final from = dragging ?? wanted ?? corner(screen);
    final kinds = [
      if (collapsed)
        _PanelKind.bubble
      else ...[
        if (isWide(screen)) _PanelKind.large,
        _PanelKind.medium,
        _PanelKind.bar,
      ],
    ];
    for (final kind in kinds) {
      final size = sizeOf(kind, screen);
      final at = place(from, size, screen, obstacles);
      if (at != null) return (kind, at & size);
    }
    // Nút tròn không còn chỗ thì cũng nằm trên thanh tiêu đề.
    return (kinds.last, titleBar(screen) & sizeOf(kinds.last, screen));
  }

  Widget pip(_PanelKind kind, Rect rect, Rect screen) {
    final position = dragging ?? rect.topLeft;
    return Positioned(
      left: position.dx,
      top: position.dy,
      width: rect.width,
      height: rect.height,
      child: GestureDetector(
        onPanStart: (_) => setState(() => dragging = rect.topLeft),
        onPanUpdate: (d) => setState(() => dragging = dragging! + d.delta),
        onPanEnd: (_) => setState(() {
          // Nhớ chỗ khung thật sự nằm, để lúc thu gọn nút tròn ở đúng chỗ đó.
          wanted = choosePanel(screen).$2.topLeft;
          dragging = null;
        }),
        onPanCancel: () => setState(() => dragging = null),
        child: Material(
          color: AppTheme.surface,
          elevation: 10,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(switch (kind) {
              _PanelKind.bar || _PanelKind.bubble => 28,
              _ => 14,
            }),
            side: kind == _PanelKind.bubble
                ? BorderSide.none
                : const BorderSide(color: AppTheme.gold),
          ),
          child: switch (kind) {
            _PanelKind.large => largePanel(),
            _PanelKind.medium => mediumPanel(),
            _PanelKind.bar => barPanel(),
            _PanelKind.bubble => bubble(),
          },
        ),
      ),
    );
  }

  // ------------------------------------------------- Cuộc gọi đến và thông báo

  Widget card(Rect rect, {required Color border, required Widget child}) {
    return Positioned.fromRect(
      rect: rect,
      child: Material(
        color: AppTheme.surface,
        elevation: 14,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(rect.height < 60 ? 24 : 12),
          side: BorderSide(color: border),
        ),
        child: child,
      ),
    );
  }

  Widget incomingPopup(Rect screen) {
    const full = Size(300, 132);
    final countdown = 'Tự hủy sau ${CallController.clockText(call.ringLeft)}';
    final icon = Icon(
      call.video ? Icons.videocam : Icons.call,
      color: AppTheme.gold,
      size: 22,
    );
    Text title(double size) => Text(
      call.statusText,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: size, fontWeight: FontWeight.bold),
    );
    Text subtitle(double size) => Text(
      countdown,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: size, color: AppTheme.muted),
    );

    final at = place(corner(screen), full, screen, obstacles);
    if (at != null) {
      return card(
        at & full,
        border: AppTheme.gold,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  icon,
                  const SizedBox(width: 8),
                  Expanded(child: title(16)),
                ],
              ),
              const SizedBox(height: 4),
              subtitle(13),
              const Spacer(),
              Row(
                children: [
                  Expanded(child: solidControl('Từ chối', red, call.reject)),
                  const SizedBox(width: 10),
                  Expanded(child: solidControl('Chấp nhận', blue, call.accept)),
                ],
              ),
            ],
          ),
        ),
      );
    }

    // Điện thoại nhỏ: thu lại thành một thanh để không che bàn cờ, đồng hồ.
    final bar = Size(barWidth(screen), 48);
    return card(
      (place(corner(screen), bar, screen, obstacles) ?? titleBar(screen)) & bar,
      border: AppTheme.gold,
      child: Row(
        children: [
          const SizedBox(width: 10),
          icon,
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [title(12), subtitle(11)],
            ),
          ),
          iconControl(
            label: 'Từ chối',
            icon: Icons.call_end,
            color: Colors.white,
            background: red,
            onPressed: call.reject,
          ),
          const SizedBox(width: 6),
          iconControl(
            label: 'Chấp nhận',
            icon: Icons.call,
            color: Colors.white,
            background: blue,
            onPressed: call.accept,
          ),
          const SizedBox(width: 7),
        ],
      ),
    );
  }

  Widget noticeCard(CallNotice value, Rect screen, Rect? panel) {
    final width = screen.width.clamp(0.0, 300.0);
    final avoid = [...obstacles, ?panel];
    // Đang gọi thì nằm ngay dưới khung cuộc gọi.
    final from = panel == null
        ? corner(screen)
        : panel.bottomLeft + const Offset(0, gap);
    final color = value.info ? AppTheme.gold : AppTheme.danger;

    if (value.sticky) {
      final size = Size(width, 184);
      // Hướng dẫn bật lại quyền cần đọc được, nên khi hết chỗ thì đặt sát đáy.
      final at =
          place(from, size, screen, avoid) ??
          Offset(screen.right - width, screen.bottom - size.height);
      return card(
        at & size,
        border: color,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: SingleChildScrollView(
                  child: Text(
                    value.text,
                    style: const TextStyle(fontSize: 14, height: 1.35),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: textControl(label: 'Đóng', onPressed: closeNotice),
                  ),
                  if (value.offerVoice) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: solidControl('Gọi thoại', blue, () {
                        closeNotice();
                        call.call(withVideo: false);
                      }),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      );
    }

    final full = Size(width, 64);
    final bar = Size(barWidth(screen), 48);
    final fullAt = place(from, full, screen, avoid);
    final rect = fullAt != null
        ? fullAt & full
        : (place(from, bar, screen, avoid) ?? titleBar(screen)) & bar;
    return card(
      rect,
      border: color,
      child: InkWell(
        onTap: closeNotice,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              value.text,
              maxLines: fullAt != null ? 3 : 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: fullAt != null ? 14 : 12,
                color: color,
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
    measureAfterFrame();

    return NotificationListener<ScrollNotification>(
      onNotification: (_) {
        measureAfterFrame();
        return false;
      },
      child: ListenableBuilder(
        listenable: call,
        child: widget.child,
        builder: (context, child) {
          measureAfterFrame();
          final panel = call.inCall ? choosePanel(screen) : null;
          return Stack(
            children: [
              Positioned.fill(child: child!),
              if (call.phase == CallPhase.incoming) incomingPopup(screen),
              if (panel != null) pip(panel.$1, panel.$2, screen),
              if (notice case final value?)
                noticeCard(value, screen, panel?.$2),
            ],
          );
        },
      ),
    );
  }
}

extension on Widget {
  /// Phủ kín [cover] lên trên widget này.
  Widget withCover(Widget cover) =>
      Stack(fit: StackFit.expand, children: [this, cover]);
}
