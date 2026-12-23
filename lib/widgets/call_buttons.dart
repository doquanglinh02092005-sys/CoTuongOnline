import 'package:material_ui/material_ui.dart';

import '../call/call_controller.dart';
import '../theme/app_theme.dart';

/// Hai nút bắt đầu gọi thoại và gọi video.
class CallButtons extends StatelessWidget {
  final CallController call;
  final bool enabled;

  const CallButtons({super.key, required this.call, required this.enabled});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: call,
      builder: (context, _) {
        final ready = enabled && call.phase == CallPhase.idle;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              onPressed: ready ? () => call.call(withVideo: false) : null,
              tooltip: 'Gọi thoại',
              color: AppTheme.gold,
              icon: const Icon(Icons.call_outlined),
            ),
            IconButton(
              onPressed: ready ? () => call.call(withVideo: true) : null,
              tooltip: 'Gọi video',
              color: AppTheme.gold,
              icon: const Icon(Icons.videocam_outlined),
            ),
          ],
        );
      },
    );
  }
}
