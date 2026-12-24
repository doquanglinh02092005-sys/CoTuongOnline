import 'package:material_ui/material_ui.dart';

import '../models/chess_piece.dart';
import '../theme/app_theme.dart';

/// Hàng quân đã bị ăn của một bên.
class CapturedPieces extends StatelessWidget {
  final bool red;
  final List<ChessPiece> pieces;

  const CapturedPieces({super.key, required this.red, required this.pieces});

  @override
  Widget build(BuildContext context) {
    final color = red ? const Color(0xFF9E241C) : const Color(0xFF29221C);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Quân ${red ? "đỏ" : "đen"} mất: ${pieces.length}',
          style: const TextStyle(color: AppTheme.muted, fontSize: 12),
        ),
        const SizedBox(height: 5),
        if (pieces.isEmpty)
          const Text('Chưa mất quân nào', style: TextStyle(fontSize: 13))
        else
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final piece in pieces)
                Container(
                  width: 27,
                  height: 27,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const RadialGradient(
                      center: Alignment(-0.4, -0.5),
                      colors: [
                        Color(0xFFFFF0C9),
                        Color(0xFFE6BB7B),
                        Color(0xFFB17B3C),
                      ],
                    ),
                    border: Border.all(color: color, width: 1.5),
                  ),
                  child: Text(
                    piece.name,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.1,
                      fontWeight: FontWeight.bold,
                      color: color,
                      fontFamilyFallback: const [
                        'STKaiti',
                        'KaiTi',
                        'Songti SC',
                        'Noto Serif CJK SC',
                      ],
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}
