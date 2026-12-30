import 'package:material_ui/material_ui.dart';

import '../game/local_game_store.dart';
import '../theme/app_theme.dart';
import 'birth_date_field.dart';
import 'chess_board.dart';

/// Bàn cờ thu nhỏ và thông tin tóm tắt của một ván đã lưu.
class SavedGameInfo extends StatelessWidget {
  final SavedGame game;
  final String title;

  const SavedGameInfo({super.key, required this.game, required this.title});

  static String _two(int n) => '$n'.padLeft(2, '0');

  static String _clock(int ms) =>
      '${_two(ms ~/ 60000)}:${_two(ms ~/ 1000 % 60)}';

  @override
  Widget build(BuildContext context) {
    final moves = game.moves.length;
    final at = game.savedAt;
    final lines = [
      if (game.vsBot) game.opponent,
      '$moves nước · Lượt quân ${moves.isEven ? "đỏ" : "đen"}',
      if (game.game['minutes'] == 0)
        'Không giới hạn thời gian'
      else
        'Đỏ ${_clock(game.redMs)} · Đen ${_clock(game.blackMs)}',
      'Lưu lúc ${_two(at.hour)}:${_two(at.minute)}, ${formatDate(at)}',
    ];

    return Row(
      children: [
        SizedBox(
          width: 90,
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: ChessBoard(
                pieces: game.pieces,
                flipped: game.flipped,
                enabled: false,
                onSquareTap: (_, _) {},
              ),
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: AppTheme.gold,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              for (final line in lines)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(line, style: const TextStyle(fontSize: 12)),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
