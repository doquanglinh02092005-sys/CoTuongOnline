import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../game/xiangqi_rules.dart';
import '../models/chess_piece.dart';

class ChessBoard extends StatelessWidget {
  final List<ChessPiece> pieces;
  final int? selectedIndex;
  final void Function(int row, int col) onSquareTap;

  /// Các ô (hàng * 9 + cột) quân đang chọn đi tới được.
  final Set<int> legalTargets;
  final Move? lastMove;
  final Move? hint;

  /// Bên có Tướng đang bị chiếu: true là đỏ, false là đen.
  final bool? checkedSide;

  /// Xoay bàn cờ để người cầm quân đen thấy quân mình ở dưới.
  final bool flipped;
  final bool enabled;

  const ChessBoard({
    super.key,
    required this.pieces,
    required this.onSquareTap,
    this.selectedIndex,
    this.legalTargets = const {},
    this.lastMove,
    this.hint,
    this.checkedSide,
    this.flipped = false,
    this.enabled = true,
  });

  int _viewRow(int row) => flipped ? 9 - row : row;
  int _viewCol(int col) => flipped ? 8 - col : col;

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

          final pieceSize = math.min(stepX, stepY) * 0.85;

          // Đặt một widget vuông vào giữa giao điểm (row, col).
          Widget at(int row, int col, double size, Widget child, [Key? key]) {
            return Positioned(
              key: key,
              left: margin + _viewCol(col) * stepX - size / 2,
              top: margin + _viewRow(row) * stepY - size / 2,
              width: size,
              height: size,
              child: IgnorePointer(child: child),
            );
          }

          return Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),

              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFF5D49D), Color(0xFFD6A566)],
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
              // Trình đọc màn hình gửi thao tác chạm không kèm tọa độ, nên phải
              // để trình duyệt chuyển cú nhấp thật xuống bàn cờ.
              excludeFromSemantics: true,

              onTapUp: !enabled
                  ? null
                  : (event) {
                      final col = ((event.localPosition.dx - margin) / stepX)
                          .round();

                      final row = ((event.localPosition.dy - margin) / stepY)
                          .round();

                      if (row >= 0 && row < 10 && col >= 0 && col < 9) {
                        onSquareTap(_viewRow(row), _viewCol(col));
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

                  if (lastMove case final move?) ...[
                    at(
                      move.fromRow,
                      move.fromCol,
                      pieceSize * 0.5,
                      const SquareMark(color: Color(0xFF2F6FB0), filled: true),
                    ),
                    at(
                      move.toRow,
                      move.toCol,
                      pieceSize * 1.16,
                      const SquareMark(color: Color(0xFF2F6FB0)),
                    ),
                  ],

                  for (final piece in pieces)
                    if (piece.isRed == checkedSide &&
                        (piece.name == '帥' || piece.name == '將'))
                      at(
                        piece.row,
                        piece.col,
                        pieceSize * 1.5,
                        const CheckGlow(),
                      ),

                  // Khóa theo ô để hiệu ứng chọn không nhảy sang quân khác.
                  for (int i = 0; i < pieces.length; i++)
                    at(
                      pieces[i].row,
                      pieces[i].col,
                      pieceSize,
                      buildPiece(pieces[i], pieceSize, selectedIndex == i),
                      ValueKey((pieces[i].row, pieces[i].col, pieces[i].name)),
                    ),

                  if (hint case final move?) ...[
                    at(
                      move.fromRow,
                      move.fromCol,
                      pieceSize * 1.16,
                      const SquareMark(color: Color(0xFF7A3FA0)),
                    ),
                    at(
                      move.toRow,
                      move.toCol,
                      pieceSize * 1.16,
                      const SquareMark(color: Color(0xFF7A3FA0)),
                    ),
                  ],

                  for (final target in legalTargets)
                    at(
                      target ~/ 9,
                      target % 9,
                      _isOccupied(target) ? pieceSize * 1.12 : pieceSize * 0.34,
                      LegalMark(capture: _isOccupied(target)),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  bool _isOccupied(int square) =>
      pieces.any((p) => p.row * 9 + p.col == square);

  // Thiết kế quân cờ
  Widget buildPiece(ChessPiece piece, double size, bool selected) {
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
          colors: [Color(0xFFFFF0C9), Color(0xFFE6BB7B), Color(0xFFB17B3C)],
        ),

        border: Border.all(
          color: selected ? Colors.green : const Color(0xFF805327),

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
          border: Border.all(color: color, width: 1),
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

// Khung vuông đánh dấu nước vừa đi hoặc nước gợi ý
class SquareMark extends StatelessWidget {
  final Color color;
  final bool filled;

  const SquareMark({super.key, required this.color, this.filled = false});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: filled ? color.withValues(alpha: 0.45) : null,
        borderRadius: BorderRadius.circular(6),
        border: filled ? null : Border.all(color: color, width: 2.5),
      ),
    );
  }
}

// Ô đi được: chấm tròn nếu trống, vòng đỏ nếu ăn được quân
class LegalMark extends StatelessWidget {
  final bool capture;

  const LegalMark({super.key, required this.capture});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: capture ? null : const Color(0xD92E7D4F),
        border: capture
            ? Border.all(color: const Color(0xFFC62828), width: 3)
            : null,
      ),
    );
  }
}

// Vầng đỏ nhấp nháy quanh Tướng đang bị chiếu
class CheckGlow extends StatefulWidget {
  const CheckGlow({super.key});

  @override
  State<CheckGlow> createState() => _CheckGlowState();
}

class _CheckGlowState extends State<CheckGlow>
    with SingleTickerProviderStateMixin {
  late final controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
  )..repeat(reverse: true);

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: controller.drive(Tween(begin: 0.45, end: 1.0)),
      child: const DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [Color(0xFFFF1F1F), Color(0xCCFF1F1F), Color(0x00FF1F1F)],
            stops: [0, 0.7, 1],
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
    return Offset(margin + col * stepX, margin + row * stepY);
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
        Rect.fromLTWH(4, 4, size.width - 8, size.height - 8),
        const Radius.circular(8),
      ),
      paint,
    );

    // 10 đường ngang
    for (int row = 0; row < 10; row++) {
      canvas.drawLine(point(row, 0), point(row, 8), paint);
    }

    // 9 đường dọc
    for (int col = 0; col < 9; col++) {
      if (col == 0 || col == 8) {
        canvas.drawLine(point(0, col), point(9, col), paint);
      } else {
        canvas.drawLine(point(0, col), point(4, col), paint);

        canvas.drawLine(point(5, col), point(9, col), paint);
      }
    }

    // Cung Tướng đen
    canvas.drawLine(point(0, 3), point(2, 5), paint);

    canvas.drawLine(point(0, 5), point(2, 3), paint);

    // Cung Tướng đỏ
    canvas.drawLine(point(7, 3), point(9, 5), paint);

    canvas.drawLine(point(7, 5), point(9, 3), paint);

    // Sở Hà - Hán Giới
    drawText(canvas, '楚 河', 2);
    drawText(canvas, '漢 界', 6);
  }

  void drawText(Canvas canvas, String text, int col) {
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
