import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../game/bot_engine.dart';
import '../game/game_controller.dart';
import '../game/local_game_store.dart';
import '../services/app_services.dart';
import '../theme/app_theme.dart';
import '../widgets/saved_game_info.dart';
import 'chess_screen.dart';

/// Chọn mức độ, màu quân và thời gian trước khi chơi với máy.
class BotSetupScreen extends StatefulWidget {
  final String username;

  const BotSetupScreen({super.key, required this.username});

  @override
  State<BotSetupScreen> createState() => _BotSetupScreenState();
}

class _BotSetupScreenState extends State<BotSetupScreen> {
  BotLevel level = BotLevel.easy;

  /// Quân của người chơi; null là ngẫu nhiên.
  bool? humanIsRed = true;
  int minutes = 10;

  void start() {
    final opponent = 'Máy · ${level.label}';
    final red = humanIsRed ?? Random().nextBool();
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => ChessScreen(
          username: widget.username,
          opponent: opponent,
          mode: 'Chơi với máy',
          controller: LocalGameController(
            minutes: minutes,
            prefs: AppServices.instance.prefs,
            botLevel: level,
            humanIsRed: red,
            opponent: opponent,
            mode: 'Chơi với máy',
          ),
        ),
      ),
    );
  }

  LocalGameStore get games => AppServices.instance.games;

  // Mở lại ván đã để dở lần trước
  void resume() {
    final controller = games.resumePaused();
    if (controller == null) {
      setState(() {});
      return;
    }
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => ChessScreen(
          username: widget.username,
          opponent: controller.opponent,
          mode: controller.mode,
          controller: controller,
        ),
      ),
    );
  }

  Widget card({required Widget child, Color border = AppTheme.border}) {
    return Container(
      width: 440,
      padding: const EdgeInsets.all(20),
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: border),
      ),
      child: child,
    );
  }

  Widget pausedCard(SavedGame game) {
    return card(
      border: AppTheme.gold,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SavedGameInfo(game: game, title: 'Ván đang dở'),
          const SizedBox(height: 14),
          ElevatedButton.icon(
            onPressed: resume,
            icon: const Icon(Icons.play_arrow),
            label: const Text('TIẾP TỤC VÁN DỞ'),
          ),
        ],
      ),
    );
  }

  Widget statsCard() {
    final stats = games.botStats;
    final wins = stats.values.fold(0, (sum, s) => sum + s.wins);
    final losses = stats.values.fold(0, (sum, s) => sum + s.losses);

    TableRow row(String label, int win, int lose, {bool bold = false}) {
      final total = win + lose;
      final style = TextStyle(
        fontWeight: bold ? FontWeight.bold : null,
        fontSize: 13,
      );
      Widget cell(String text, {Color? color, bool first = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Text(
          text,
          textAlign: first ? TextAlign.start : TextAlign.center,
          style: style.copyWith(color: color),
        ),
      );
      return TableRow(
        children: [
          cell(label, first: true),
          cell('$win', color: AppTheme.success),
          cell('$lose', color: AppTheme.danger),
          cell(total == 0 ? '–' : '${(win * 100 / total).round()}%'),
        ],
      );
    }

    Widget head(String text) => Text(
      text,
      textAlign: TextAlign.center,
      style: const TextStyle(color: AppTheme.muted, fontSize: 12),
    );

    return card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Thống kê với máy',
            style: TextStyle(
              color: AppTheme.gold,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
          const Divider(),
          Table(
            columnWidths: const {0: FlexColumnWidth(1.6)},
            children: [
              TableRow(
                children: [
                  const SizedBox(),
                  head('Thắng'),
                  head('Thua'),
                  head('Tỉ lệ'),
                ],
              ),
              for (final MapEntry(:key, :value) in stats.entries)
                row(key.label, value.wins, value.losses),
              row('Tổng', wins, losses, bold: true),
            ],
          ),
        ],
      ),
    );
  }

  Widget levelTile(BotLevel value) {
    final selected = value == level;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: selected ? const Color(0xFF6B4E2E) : const Color(0xFF241C17),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? AppTheme.gold : const Color(0xFF67513D),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          onTap: () => setState(() => level = value),
          selected: selected,
          leading: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final l in BotLevel.values)
                Icon(
                  l.index <= value.index ? Icons.star : Icons.star_border,
                  size: 16,
                  color: AppTheme.gold,
                ),
            ],
          ),
          title: Text(value.label),
          subtitle: Text(
            value.description,
            style: const TextStyle(color: AppTheme.muted, fontSize: 12),
          ),
        ),
      ),
    );
  }

  Widget chips<T>(
    List<(T, String)> options,
    T value,
    ValueChanged<T> onChanged,
  ) {
    return Wrap(
      spacing: 12,
      runSpacing: 8,
      children: [
        for (final (option, label) in options)
          ChoiceChip(
            label: Text(label),
            selected: option == value,
            onSelected: (_) => setState(() => onChanged(option)),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final paused = games.paused;
    return Scaffold(
      appBar: AppBar(title: const Text('CHƠI VỚI MÁY')),
      body: GameBackground(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                if (paused != null) pausedCard(paused),
                Container(
                  width: 440,
                  padding: const EdgeInsets.all(28),
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: AppTheme.gold),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Icon(
                        Icons.smart_toy_outlined,
                        size: 56,
                        color: AppTheme.gold,
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'Chọn mức độ',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.gold,
                        ),
                      ),
                      const SizedBox(height: 18),
                      ...BotLevel.values.map(levelTile),
                      const SizedBox(height: 8),
                      const Text('Phe của bạn'),
                      const SizedBox(height: 8),
                      chips(
                        const [
                          (true, 'Đỏ (đi trước)'),
                          (false, 'Đen (máy đi trước)'),
                          (null, 'Ngẫu nhiên'),
                        ],
                        humanIsRed,
                        (v) => humanIsRed = v,
                      ),
                      const SizedBox(height: 16),
                      const Text('Thời gian mỗi bên'),
                      const SizedBox(height: 8),
                      chips(
                        const [
                          (5, '5 phút'),
                          (10, '10 phút'),
                          (15, '15 phút'),
                          (30, '30 phút'),
                          (0, 'Không giới hạn'),
                        ],
                        minutes,
                        (v) => minutes = v,
                      ),
                      const SizedBox(height: 26),
                      ElevatedButton(
                        onPressed: start,
                        child: const Text('BẮT ĐẦU'),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton(
                        onPressed: () => Navigator.maybePop(context),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 44),
                        ),
                        child: const Text('Hủy'),
                      ),
                    ],
                  ),
                ),
                statsCard(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
