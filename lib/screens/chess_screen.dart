import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

class ChessScreen extends StatelessWidget {
  final String username;
  final String opponent;
  final String mode;
  final int minutes;

  const ChessScreen({
    super.key,
    required this.username,
    this.opponent = 'Đối thủ',
    this.mode = 'Hai người chơi',
    this.minutes = 10,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(mode)),
      body: GameBackground(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.construction, size: 70, color: AppTheme.gold),
              const SizedBox(height: 20),
              const Text(
                'Màn hình thi đấu',
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              const Text(
                'Giao diện bàn cờ đang được phát triển.',
                style: TextStyle(color: AppTheme.muted),
              ),
              const SizedBox(height: 24),
              ElevatedButton(
                onPressed: () {
                  Navigator.pop(context);
                },
                child: const Text('Quay lại'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
