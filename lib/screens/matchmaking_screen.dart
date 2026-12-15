import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'chess_screen.dart';

class MatchmakingScreen extends StatefulWidget {
  final String username;

  const MatchmakingScreen({super.key, required this.username});

  @override
  State<MatchmakingScreen> createState() => _MatchmakingScreenState();
}

class _MatchmakingScreenState extends State<MatchmakingScreen> {
  int minutes = 10;
  bool searching = false;
  Timer? timer;

  void findMatch() {
    setState(() => searching = true);

    timer = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;

      setState(() => searching = false);

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => ChessScreen(
            username: widget.username,
            opponent: 'KyThu2026',
            mode: 'Chơi Online',
            minutes: minutes,
          ),
        ),
      );
    });
  }

  void cancel() {
    timer?.cancel();
    setState(() => searching = false);
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('CHƠI ONLINE')),
      body: GameBackground(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Container(
              width: 440,
              padding: const EdgeInsets.all(32),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: AppTheme.gold),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.public, size: 64, color: AppTheme.gold),
                  const SizedBox(height: 20),
                  Text(
                    searching ? 'Đang tìm đối thủ...' : 'Tìm trận đấu',
                    style: const TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.gold,
                    ),
                  ),
                  const SizedBox(height: 15),
                  const Text('Chế độ trình diễn Front-end'),
                  const SizedBox(height: 28),
                  if (searching) ...[
                    const CircularProgressIndicator(),
                    const SizedBox(height: 24),
                    OutlinedButton(
                      onPressed: cancel,
                      child: const Text('Hủy tìm trận'),
                    ),
                  ] else ...[
                    const Text('Thời gian mỗi người'),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 12,
                      children: [5, 10, 15].map((time) {
                        return ChoiceChip(
                          label: Text('$time phút'),
                          selected: minutes == time,
                          onSelected: (_) {
                            setState(() => minutes = time);
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 28),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: findMatch,
                        child: const Text('TÌM ĐỐI THỦ'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
