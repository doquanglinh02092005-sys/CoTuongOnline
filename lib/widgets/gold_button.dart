import 'package:material_ui/material_ui.dart';

class GoldButton extends StatefulWidget {
  final String title;
  final String subtitle;
  final String symbol;
  final VoidCallback onTap;

  const GoldButton({
    super.key,
    required this.title,
    required this.subtitle,
    required this.symbol,
    required this.onTap,
  });

  @override
  State<GoldButton> createState() => _GoldButtonState();
}

class _GoldButtonState extends State<GoldButton> {
  bool hover = false;
  bool pressed = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,

      onEnter: (_) {
        setState(() => hover = true);
      },

      onExit: (_) {
        setState(() {
          hover = false;
          pressed = false;
        });
      },

      child: GestureDetector(
        onTap: widget.onTap,

        onTapDown: (_) {
          setState(() => pressed = true);
        },

        onTapUp: (_) {
          setState(() => pressed = false);
        },

        onTapCancel: () {
          setState(() => pressed = false);
        },

        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),

          width: 440,
          constraints: const BoxConstraints(minHeight: 88),

          padding: const EdgeInsets.all(5),

          transform: Matrix4.translationValues(
            0,
            pressed ? 3.0 : (hover ? -3.0 : 0.0),
            0,
          ),

          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),

            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: hover
                  ? const [Color(0xFFFFE4A5), Color(0xFFDDB16D)]
                  : const [Color(0xFFF1D394), Color(0xFFC79751)],
            ),

            border: Border.all(color: const Color(0xFFF5D99F), width: 2),

            boxShadow: [
              const BoxShadow(color: Color(0xFF77502B), offset: Offset(0, 5)),

              BoxShadow(
                color: hover
                    ? const Color(0xFFE9C17C).withValues(alpha: 0.25)
                    : Colors.black38,
                blurRadius: hover ? 25 : 12,
                offset: const Offset(0, 7),
              ),
            ],
          ),

          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),

            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(15),

              border: Border.all(color: const Color(0xFF996C38), width: 1.5),
            ),

            child: Row(
              children: [
                buildPiece(),

                const SizedBox(width: 15),

                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,

                    children: [
                      Text(
                        widget.title,
                        style: const TextStyle(
                          color: Color(0xFF40291B),
                          fontSize: 21,
                          fontWeight: FontWeight.bold,
                        ),
                      ),

                      const SizedBox(height: 5),

                      Text(
                        widget.subtitle,
                        style: const TextStyle(
                          color: Color(0xFF735034),
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(width: 8),

                Icon(
                  Icons.arrow_forward_ios_rounded,
                  size: 18,
                  color: hover
                      ? const Color(0xFF90291F)
                      : const Color(0xFF79502B),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget buildPiece() {
    return Container(
      width: 58,
      height: 58,

      padding: const EdgeInsets.all(4),

      decoration: BoxDecoration(
        shape: BoxShape.circle,

        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFFEDC2), Color(0xFFE0B574), Color(0xFFB27D3E)],
        ),

        border: Border.all(color: const Color(0xFF92602D), width: 2),

        boxShadow: const [
          BoxShadow(color: Colors.black38, blurRadius: 5, offset: Offset(0, 4)),
        ],
      ),

      child: Container(
        alignment: Alignment.center,

        decoration: BoxDecoration(
          shape: BoxShape.circle,

          border: Border.all(color: const Color(0xFFB38B53), width: 1),
        ),

        child: Text(
          widget.symbol,
          style: const TextStyle(
            fontSize: 32,
            fontWeight: FontWeight.bold,
            color: Color(0xFF98291F),
            height: 1,
            shadows: [Shadow(color: Color(0x80FFFFFF), offset: Offset(0, 1))],
          ),
        ),
      ),
    );
  }
}
