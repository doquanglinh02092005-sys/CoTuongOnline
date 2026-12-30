import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../game/xiangqi_rules.dart';
import '../models/chess_piece.dart';

/// Bàn cờ: bấm chọn rồi bấm ô đến, hoặc kéo thả quân.
class ChessBoard extends StatefulWidget {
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

  /// Bên được kéo quân: true là đỏ, false là đen, null là không ai.
  final bool? movable;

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
    this.movable,
  });

  @override
  State<ChessBoard> createState() => _ChessBoardState();
}

class _ChessBoardState extends State<ChessBoard> {
  List<ChessPiece> get pieces => widget.pieces;
  bool get flipped => widget.flipped;

  /// Quân đang kéo và vị trí ngón tay (hoặc chuột) trên bàn cờ.
  (int, int)? dragFrom;
  Offset dragAt = Offset.zero;
  bool wasSelected = false;

  int _viewRow(int row) => flipped ? 9 - row : row;
  int _viewCol(int col) => flipped ? 8 - col : col;

  @override
  void didUpdateWidget(ChessBoard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Bàn cờ bị khóa giữa chừng thì quân đang kéo về chỗ cũ.
    if (!widget.enabled) dragFrom = null;
  }

  bool canDrag((int, int)? square) =>
      widget.enabled &&
      square != null &&
      pieces.any((p) => (p.row, p.col) == square && p.isRed == widget.movable);

  void startDrag((int, int) square, Offset at) {
    final i = widget.selectedIndex;
    wasSelected =
        i != null && i >= 0 && (pieces[i].row, pieces[i].col) == square;
    if (!wasSelected) widget.onSquareTap(square.$1, square.$2);
    setState(() {
      dragFrom = square;
      dragAt = at;
    });
  }

  void endDrag((int, int)? to) {
    final from = dragFrom;
    if (from == null) return;
    setState(() => dragFrom = null);
    if (to == null) return;
    // Thả tại chỗ là một cú bấm: bấm lại quân đang chọn thì bỏ chọn.
    if (to == from) {
      if (wasSelected) widget.onSquareTap(to.$1, to.$2);
      return;
    }
    // Thả nhầm lên quân mình thì chỉ trả quân về, không chọn quân kia.
    if (!canDrag(to)) widget.onSquareTap(to.$1, to.$2);
  }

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

          // Ô gần vị trí chạm nhất, null nếu ở ngoài bàn cờ.
          (int, int)? squareAt(Offset p) {
            final col = ((p.dx - margin) / stepX).round();
            final row = ((p.dy - margin) / stepY).round();
            if (row < 0 || row > 9 || col < 0 || col > 8) return null;
            return (_viewRow(row), _viewCol(col));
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

            child: RawGestureDetector(
              behavior: HitTestBehavior.opaque,
              // Trình đọc màn hình gửi thao tác chạm không kèm tọa độ, nên phải
              // để trình duyệt chuyển cú nhấp thật xuống bàn cờ.
              excludeFromSemantics: true,

              gestures: {
                TapGestureRecognizer:
                    GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                      TapGestureRecognizer.new,
                      (tap) => tap.onTapUp = !widget.enabled
                          ? null
                          : (event) {
                              final square = squareAt(event.localPosition);
                              if (square != null) {
                                widget.onSquareTap(square.$1, square.$2);
                              }
                            },
                    ),
                PieceDragRecognizer:
                    GestureRecognizerFactoryWithHandlers<PieceDragRecognizer>(
                      PieceDragRecognizer.new,
                      (drag) => drag
                        ..canStart = ((at) => canDrag(squareAt(at)))
                        ..onStart = (event) {
                          final square = squareAt(event.localPosition);
                          if (canDrag(square)) {
                            startDrag(square!, event.localPosition);
                          }
                        }
                        ..onUpdate = (event) {
                          if (dragFrom != null) {
                            setState(() => dragAt = event.localPosition);
                          }
                        }
                        ..onEnd = ((_) => endDrag(squareAt(dragAt)))
                        ..onCancel = (() => endDrag(null)),
                    ),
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

                  if (widget.lastMove case final move?) ...[
                    at(
                      move.fromRow,
                      move.fromCol,
                      pieceSize * 0.5,
                      const LastMoveMark(filled: true),
                    ),
                    at(
                      move.toRow,
                      move.toCol,
                      pieceSize * 1.24,
                      const LastMoveMark(),
                    ),
                  ],

                  for (final piece in pieces)
                    if (piece.isRed == widget.checkedSide &&
                        (piece.name == '帥' || piece.name == '將'))
                      at(
                        piece.row,
                        piece.col,
                        pieceSize * 1.5,
                        const CheckGlow(),
                      ),

                  // Khóa theo ô để hiệu ứng chọn không nhảy sang quân khác.
                  for (int i = 0; i < pieces.length; i++)
                    if ((pieces[i].row, pieces[i].col) != dragFrom)
                      at(
                        pieces[i].row,
                        pieces[i].col,
                        pieceSize,
                        buildPiece(
                          pieces[i],
                          pieceSize,
                          widget.selectedIndex == i,
                        ),
                        ValueKey((
                          pieces[i].row,
                          pieces[i].col,
                          pieces[i].name,
                        )),
                      ),

                  // Gợi ý: vòng xanh quanh quân cần đi, chấm xanh ở ô đến
                  // (vòng xanh nếu nước đó ăn quân).
                  if (widget.hint case final move?) ...[
                    at(
                      move.fromRow,
                      move.fromCol,
                      pieceSize * 1.24,
                      const HintMark(ring: true),
                    ),
                    if (_isOccupied(move.to))
                      at(
                        move.toRow,
                        move.toCol,
                        pieceSize * 1.24,
                        const HintMark(ring: true),
                      )
                    else
                      at(
                        move.toRow,
                        move.toCol,
                        pieceSize * 0.46,
                        const HintMark(ring: false),
                      ),
                  ],

                  for (final target in widget.legalTargets)
                    at(
                      target ~/ 9,
                      target % 9,
                      _isOccupied(target) ? pieceSize * 1.12 : pieceSize * 0.34,
                      LegalMark(capture: _isOccupied(target)),
                    ),

                  // Quân đang kéo đi theo ngón tay, nằm trên cùng.
                  for (final piece in pieces)
                    if ((piece.row, piece.col) == dragFrom)
                      Positioned(
                        left: dragAt.dx - pieceSize * 0.6,
                        top: dragAt.dy - pieceSize * 0.6,
                        width: pieceSize * 1.2,
                        height: pieceSize * 1.2,
                        child: IgnorePointer(
                          child: buildPiece(piece, pieceSize * 1.2, true),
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

/// Nhận kéo ngay khi chạm vào quân đi được, để trang không cuộn theo ngón tay.
class PieceDragRecognizer extends PanGestureRecognizer {
  bool Function(Offset at) canStart = (_) => false;

  PieceDragRecognizer() {
    dragStartBehavior = DragStartBehavior.down;
  }

  @override
  bool isPointerAllowed(PointerEvent event) =>
      super.isPointerAllowed(event) && canStart(event.localPosition);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

// Nước vừa đi: chấm xanh dương ở ô cũ, vòng xanh dương ở ô mới
class LastMoveMark extends StatelessWidget {
  static const color = Color(0xFF2F6FB0);

  final bool filled;

  const LastMoveMark({super.key, this.filled = false});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: filled ? color.withValues(alpha: 0.7) : null,
        border: filled ? null : Border.all(color: color, width: 3.5),
      ),
    );
  }
}

// Ô của nước gợi ý
class HintMark extends StatelessWidget {
  static const color = Color(0xFF1E9E4A);

  final bool ring;

  const HintMark({super.key, required this.ring});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: ring ? null : color,
        border: Border.all(
          color: ring ? color : Colors.white,
          width: ring ? 4.5 : 1.5,
        ),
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
