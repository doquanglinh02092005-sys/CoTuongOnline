
import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';

import '../models/chess_piece.dart';

class ChessBoard extends StatelessWidget {
  final List<ChessPiece> pieces;
  final int? selectedIndex;
  final void Function(int row, int col) onSquareTap;

  const ChessBoard({
    super.key,
    required this.pieces,
    required this.onSquareTap,
    this.selectedIndex,
  });

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 9 / 10,

      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final height = constraints.maxHeight;

          final margin = width / 15;

          final stepX = (width - margin * 2) / 8;
          final stepY = (height - margin * 2) / 9;

          final pieceSize =
              math.min(stepX, stepY) * 0.85;

          return Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),

              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFFF5D49D),
                  Color(0xFFD6A566),
                ],
              ),

              boxShadow: const [
                BoxShadow(
                  color: Colors.black38,
                  blurRadius: 15,
                  offset: Offset(0, 6),
                ),
              ],
            ),

            child: GestureDetector(
              behavior: HitTestBehavior.opaque,

              onTapUp: (event) {
                final col =
                    ((event.localPosition.dx - margin)
                            / stepX)
                        .round();

                final row =
                    ((event.localPosition.dy - margin)
                            / stepY)
                        .round();

                if (row >= 0 &&
                    row < 10 &&
                    col >= 0 &&
                    col < 9) {
                  onSquareTap(row, col);
                }
              },

              child: Stack(
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: BoardPainter(
                        margin: margin,
                        stepX: stepX,
                        stepY: stepY,
                      ),
                    ),
                  ),

                  for (int i = 0; i < pieces.length; i++)
                    Positioned(
                      left: margin +
                          pieces[i].col * stepX -
                          pieceSize / 2,

                      top: margin +
                          pieces[i].row * stepY -
                          pieceSize / 2,

                      child: IgnorePointer(
                        child: buildPiece(
                          pieces[i],
                          pieceSize,
                          selectedIndex == i,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // Thiết kế quân cờ
  Widget buildPiece(
    ChessPiece piece,
    double size,
    bool selected,
  ) {
    final color = piece.isRed
        ? const Color(0xFF9E241C)
        : const Color(0xFF29221C);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),

      width: size,
      height: size,

      padding: EdgeInsets.all(size * 0.08),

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

        border: Border.all(
          color: selected
              ? Colors.green
              : const Color(0xFF805327),

          width: selected ? 3 : 1.5,
        ),

        boxShadow: [
          const BoxShadow(
            color: Colors.black38,
            blurRadius: 4,
            offset: Offset(0, 3),
          ),

          if (selected)
            const BoxShadow(
              color: Colors.greenAccent,
              blurRadius: 10,
              spreadRadius: 2,
            ),
        ],
      ),

      child: Container(
        alignment: Alignment.center,

        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: color,
            width: 1,
          ),
        ),

        child: FittedBox(
          fit: BoxFit.scaleDown,

          child: Text(
            piece.name,

            style: TextStyle(
              fontSize: size * 0.6,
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
      ),
    );
  }
}

// Vẽ bàn cờ bằng CustomPainter
class BoardPainter extends CustomPainter {
  final double margin;
  final double stepX;
  final double stepY;

  BoardPainter({
    required this.margin,
    required this.stepX,
    required this.stepY,
  });

  Offset point(int row, int col) {
    return Offset(
      margin + col * stepX,
      margin + row * stepY,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF80502A)
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke;

    // Khung ngoài
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          4,
          4,
          size.width - 8,
          size.height - 8,
        ),
        const Radius.circular(8),
      ),
      paint,
    );

    // 10 đường ngang
    for (int row = 0; row < 10; row++) {
      canvas.drawLine(
        point(row, 0),
        point(row, 8),
        paint,
      );
    }

    // 9 đường dọc
    for (int col = 0; col < 9; col++) {
      if (col == 0 || col == 8) {
        canvas.drawLine(
          point(0, col),
          point(9, col),
          paint,
        );
      } else {
        canvas.drawLine(
          point(0, col),
          point(4, col),
          paint,
        );

        canvas.drawLine(
          point(5, col),
          point(9, col),
          paint,
        );
      }
    }

    // Cung Tướng đen
    canvas.drawLine(
      point(0, 3),
      point(2, 5),
      paint,
    );

    canvas.drawLine(
      point(0, 5),
      point(2, 3),
      paint,
    );

    // Cung Tướng đỏ
    canvas.drawLine(
      point(7, 3),
      point(9, 5),
      paint,
    );

    canvas.drawLine(
      point(7, 5),
      point(9, 3),
      paint,
    );

    // Sở Hà - Hán Giới
    drawText(canvas, '楚 河', 2);
    drawText(canvas, '漢 界', 6);
  }

  void drawText(
    Canvas canvas,
    String text,
    int col,
  ) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,

        style: TextStyle(
          color: const Color(0xFF80502A),
          fontSize: stepX * 0.5,
          fontWeight: FontWeight.bold,
        ),
      ),

      textDirection: TextDirection.ltr,
    )..layout();

    painter.paint(
      canvas,
      Offset(
        margin + col * stepX - painter.width / 2,
        margin + 4.5 * stepY - painter.height / 2,
      ),
    );

    painter.dispose();
  }

  @override
  bool shouldRepaint(BoardPainter oldDelegate) {
    return oldDelegate.margin != margin ||
        oldDelegate.stepX != stepX ||
        oldDelegate.stepY != stepY;
  }
}
