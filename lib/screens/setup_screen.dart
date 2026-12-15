import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

class SetupScreen extends StatelessWidget {
  final String username;

  const SetupScreen({super.key, required this.username});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Xếp quân')),
      body: GameBackground(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.grid_on, size: 70, color: AppTheme.gold),
              const SizedBox(height: 20),
              const Text(
                'Chế độ xếp quân',
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              const Text(
                'Chức năng đang được phát triển.',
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
