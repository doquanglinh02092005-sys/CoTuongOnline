import 'package:material_ui/material_ui.dart';

import '../game/local_game_store.dart';
import '../services/app_services.dart';
import '../theme/app_theme.dart';
import '../widgets/saved_game_info.dart';
import 'chess_screen.dart';

/// Danh sách ván đã lưu trên máy này: chơi tiếp hoặc xóa.
class SavedGamesScreen extends StatefulWidget {
  final String username;

  const SavedGamesScreen({super.key, required this.username});

  @override
  State<SavedGamesScreen> createState() => _SavedGamesScreenState();
}

class _SavedGamesScreenState extends State<SavedGamesScreen> {
  LocalGameStore get games => AppServices.instance.games;

  void open(SavedGame game) {
    final controller = games.open(game);
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => ChessScreen(
          username: widget.username,
          opponent: game.opponent,
          mode: game.mode,
          controller: controller,
        ),
      ),
    );
  }

  Future<void> delete(SavedGame game) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Xóa ván đã lưu'),
        content: const Text('Ván này sẽ bị xóa và không lấy lại được.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Hủy'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Xóa ván'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    games.delete(game.id);
    setState(() {});
  }

  Widget tile(SavedGame game) {
    return Container(
      padding: const EdgeInsets.all(16),
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        children: [
          SavedGameInfo(game: game, title: game.mode),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => open(game),
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Chơi tiếp'),
                ),
              ),
              const SizedBox(width: 10),
              IconButton(
                onPressed: () => delete(game),
                tooltip: 'Xóa ván',
                icon: const Icon(Icons.delete_outline, color: AppTheme.danger),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget empty() {
    return const Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.bookmarks_outlined, size: 58, color: AppTheme.gold),
        SizedBox(height: 18),
        Text(
          'Chưa có ván nào được lưu',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        SizedBox(height: 8),
        Text(
          'Bấm "Lưu ván" khi chơi hai người hoặc chơi với máy.',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppTheme.muted, fontSize: 13),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final saved = games.saved;
    return Scaffold(
      appBar: AppBar(title: const Text('VÁN ĐÃ LƯU')),
      body: GameBackground(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: saved.isEmpty
                  ? empty()
                  : Column(children: saved.map(tile).toList()),
            ),
          ),
        ),
      ),
    );
  }
}
