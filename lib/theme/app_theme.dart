import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

class AppTheme {
  static const background = Color(0xFF211914);
  static const surface = Color(0xFF352A23);
  static const gold = Color(0xFFE9C17C);
  static const muted = Color(0xFFC6B7A4);
  static const border = Color(0xFF806039);
  static const danger = Color(0xFFE0705F);
  static const success = Color(0xFF7FC495);

  static ThemeData get darkTheme => ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: background,

    colorScheme: const ColorScheme.dark(
      primary: gold,
      onPrimary: background,
      secondary: gold,
      onSecondary: background,
      secondaryContainer: Color(0xFF6B4E2E),
      onSecondaryContainer: Color(0xFFF5E3C3),
      surface: surface,
    ),

    appBarTheme: const AppBarTheme(
      backgroundColor: background,
      foregroundColor: gold,
      elevation: 0,
    ),

    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: const Color(0xFF241C17),
      contentPadding: const EdgeInsets.all(16),

      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),

      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFF67513D)),
      ),

      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: gold),
      ),
    ),

    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        side: const BorderSide(color: border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),

    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: gold,
        foregroundColor: background,
        minimumSize: const Size(0, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
  );
}

// Nền giao diện chung
class GameBackground extends StatelessWidget {
  final Widget child;

  const GameBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(-0.5, -0.4),
          radius: 1.5,
          colors: [Color(0xFF59402B), Color(0xFF2D231B), Color(0xFF1C1612)],
        ),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(painter: _BackdropPainter()),
            ),
          ),
          Positioned.fill(child: child),
        ],
      ),
    );
  }
}

// Họa tiết trang trí nền
class _BackdropPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0xFFE9C17C).withValues(alpha: 0.08)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    final w = size.width;
    final h = size.height;

    if (w < 40 || h < 40) return;

    for (var i = 0; i < 13; i++) {
      final y = h * 0.69 + i * 15;
      final path = Path()..moveTo(0, y);

      for (double x = 0; x <= w; x += 8) {
        path.lineTo(
          x,
          y + math.sin(x / 115 + i * 0.16) * 19 + math.sin(x / 230) * 24,
        );
      }

      canvas.drawPath(path, p);
    }

    final frame = Paint()
      ..color = const Color(0xFFE9C17C).withValues(alpha: 0.19)
      ..style = PaintingStyle.stroke;

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(12, 12, w - 24, h - 24),
        const Radius.circular(16),
      ),
      frame,
    );

    for (final x in [30.0, w - 30]) {
      for (final y in [30.0, h - 30]) {
        final path = Path()
          ..moveTo(x, y - 10)
          ..lineTo(x + 10, y)
          ..lineTo(x, y + 10)
          ..lineTo(x - 10, y)
          ..close();

        canvas.drawPath(path, frame);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) {
    return false;
  }
}

// Logo dùng chung cho website
class GameCrest extends StatelessWidget {
  const GameCrest({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 220,
          height: 132,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: 128,
                height: 128,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const RadialGradient(
                    colors: [Color(0xFFAD4734), Color(0xFF631F19)],
                  ),
                  border: Border.all(
                    color: AppTheme.gold.withValues(alpha: 0.65),
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Colors.black38,
                      blurRadius: 18,
                      offset: Offset(0, 6),
                    ),
                  ],
                ),
              ),

              const Positioned(
                left: 24,
                top: 20,
                child: _CrestPiece(symbol: '帥', red: true),
              ),

              const Positioned(
                right: 24,
                bottom: 18,
                child: _CrestPiece(symbol: '將', red: false),
              ),
            ],
          ),
        ),

        const SizedBox(height: 12),

        const Text(
          'Cờ Tướng',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'Georgia',
            fontSize: 43,
            fontStyle: FontStyle.italic,
            fontWeight: FontWeight.bold,
            color: AppTheme.gold,
            shadows: [
              Shadow(
                color: Colors.black54,
                offset: Offset(0, 3),
                blurRadius: 5,
              ),
            ],
          ),
        ),

        const SizedBox(height: 8),

        const Text(
          'T I N H  H O A  K Ỳ  Đ Ạ O',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppTheme.muted, fontSize: 11),
        ),
      ],
    );
  }
}

// Quân cờ trang trí logo
class _CrestPiece extends StatelessWidget {
  final String symbol;
  final bool red;

  const _CrestPiece({required this.symbol, required this.red});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 84,
      height: 84,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,

        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFFE7AD), Color(0xFFC18B43)],
        ),

        border: Border.all(color: const Color(0xFF865626), width: 4),

        boxShadow: const [
          BoxShadow(color: Colors.black45, offset: Offset(0, 5), blurRadius: 5),
        ],
      ),

      child: Text(
        symbol,
        style: TextStyle(
          fontSize: 47,
          fontWeight: FontWeight.bold,
          color: red ? const Color(0xFF9A2920) : const Color(0xFF34251B),
        ),
      ),
    );
  }
}
