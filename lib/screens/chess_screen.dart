
import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import '../models/chess_piece.dart';
import '../widgets/chess_board.dart';

class ChessScreen extends StatefulWidget {
  final String username;
  final String opponent;
  final String mode;
  final int minutes;

  const ChessScreen({
    super.key,
    required this.username,
    this.opponent = 'Đối thủ',
    this.mode = 'Hai người chơi',
    this.minutes = 10,
  });

  @override
  State<ChessScreen> createState() =>
      _ChessScreenState();
}

class _ChessScreenState extends State<ChessScreen> {
  List<ChessPiece> pieces =
      ChessPiece.initialPieces();

  final history = <String>[];

  final snapshots = <List<ChessPiece>>[];

  int? selectedIndex;

  bool redTurn = true;

  // Tìm quân tại vị trí được chọn
  int findPiece(int row, int col) {
    return pieces.indexWhere(
      (piece) =>
          piece.row == row &&
          piece.col == col,
    );
  }

  // Chọn và di chuyển quân cờ
  void handleSquareTap(int row, int col) {
    final targetIndex = findPiece(row, col);

    // Chưa chọn quân
    if (selectedIndex == null) {
      if (targetIndex != -1 &&
          pieces[targetIndex].isRed == redTurn) {
        setState(() {
          selectedIndex = targetIndex;
        });
      }

      return;
    }

    final sourceIndex = selectedIndex!;
    final source = pieces[sourceIndex];

    // Bỏ chọn quân
    if (sourceIndex == targetIndex) {
      setState(() {
        selectedIndex = null;
      });

      return;
    }

    // Chọn quân khác cùng màu
    if (targetIndex != -1 &&
        pieces[targetIndex].isRed == source.isRed) {
      setState(() {
        selectedIndex = targetIndex;
      });

      return;
    }

    // Kiểm tra quân bị ăn
    final captured = targetIndex == -1
        ? null
        : pieces[targetIndex];

    setState(() {
      // Lưu trạng thái trước khi di chuyển
      snapshots.add(
        List<ChessPiece>.of(pieces),
      );

      // Lưu lịch sử nước đi
      final move =
          '${redTurn ? "Đỏ" : "Đen"}: '
          '${source.name} '
          '(${source.col + 1},${source.row + 1})'
          ' → (${col + 1},${row + 1})';

      history.add(
        captured == null
            ? move
            : '$move - Ăn ${captured.name}',
      );

      // Di chuyển và ăn quân
      pieces = [
        for (int i = 0; i < pieces.length; i++)
          if (i != sourceIndex &&
              i != targetIndex)
            pieces[i],

        source.moveTo(row, col),
      ];

      // Chuyển lượt cho đối phương
      redTurn = !redTurn;

      selectedIndex = null;
    });
  }

  // Hoàn tác nước đi
  void undoMove() {
    if (snapshots.isEmpty) return;

    setState(() {
      pieces = snapshots.removeLast();

      history.removeLast();

      redTurn = !redTurn;

      selectedIndex = null;
    });
  }

  // Chơi lại
  void resetGame() {
    setState(() {
      pieces = ChessPiece.initialPieces();

      history.clear();
      snapshots.clear();

      selectedIndex = null;
      redTurn = true;
    });
  }

  // Xác nhận thoát trận
  Future<void> exitGame() async {
    final confirmed = await showDialog<bool>(
      context: context,

      builder: (dialogContext) => AlertDialog(
        title: const Text('Thoát trận'),

        content: const Text(
          'Bạn có muốn thoát khỏi trận đấu?',
        ),

        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext, false);
            },

            child: const Text('Hủy'),
          ),

          ElevatedButton(
            onPressed: () {
              Navigator.pop(dialogContext, true);
            },

            child: const Text('Thoát'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      Navigator.pop(context);
    }
  }

  // Thông tin người chơi
  Widget playerInfo(
    String name,
    bool isRed,
    bool active,
  ) {
    return Container(
      padding: const EdgeInsets.all(10),

      decoration: BoxDecoration(
        color: AppTheme.surface,

        borderRadius: BorderRadius.circular(12),

        border: Border.all(
          color: active
              ? AppTheme.gold
              : const Color(0xFF806039),

          width: active ? 2 : 1,
        ),
      ),

      child: Row(
        children: [
          CircleAvatar(
            radius: 20,

            backgroundColor: isRed
                ? const Color(0xFF9E241C)
                : const Color(0xFF29221C),

            foregroundColor: Colors.white,

            child: Text(
              name.isEmpty
                  ? '?'
                  : name[0].toUpperCase(),
            ),
          ),

          const SizedBox(width: 10),

          Expanded(
            child: Column(
              crossAxisAlignment:
                  CrossAxisAlignment.start,

              children: [
                Text(
                  name,
                  overflow: TextOverflow.ellipsis,

                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                  ),
                ),

                const SizedBox(height: 4),

                Text(
                  '${isRed ? "Quân đỏ" : "Quân đen"}'
                  '${active ? " · Đến lượt đi" : ""}',

                  style: TextStyle(
                    fontSize: 12,

                    color: active
                        ? AppTheme.gold
                        : AppTheme.muted,
                  ),
                ),
              ],
            ),
          ),

          if (active)
            const Icon(
              Icons.circle,
              color: Colors.greenAccent,
              size: 12,
            ),
        ],
      ),
    );
  }

  // Khung chức năng
  Widget panel(
    String title,
    Widget child,
  ) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),

      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(12),

        border: Border.all(
          color: const Color(0xFF806039),
        ),
      ),

      child: Column(
        crossAxisAlignment:
            CrossAxisAlignment.stretch,

        children: [
          Text(
            title,

            style: const TextStyle(
              color: AppTheme.gold,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),

          const Divider(),

          const SizedBox(height: 8),

          child,
        ],
      ),
    );
  }

  // Bàn cờ và người chơi
  Widget gameBoard() {
    return Column(
      mainAxisSize: MainAxisSize.min,

      children: [
        playerInfo(
          widget.opponent,
          false,
          !redTurn,
        ),

        const SizedBox(height: 8),

        ChessBoard(
          pieces: pieces,

          selectedIndex: selectedIndex,

          onSquareTap: handleSquareTap,
        ),

        const SizedBox(height: 8),

        playerInfo(
          widget.username,
          true,
          redTurn,
        ),
      ],
    );
  }

  // Bảng chức năng bên phải
  Widget sidePanel() {
    final redCount = pieces.where(
      (piece) => piece.isRed,
    ).length;

    final blackCount = pieces.length - redCount;

    return Column(
      mainAxisSize: MainAxisSize.min,

      crossAxisAlignment:
          CrossAxisAlignment.stretch,

      children: [
        panel(
          'Thông tin trận đấu',

          Column(
            crossAxisAlignment:
                CrossAxisAlignment.start,

            children: [
              Text(
                'Chế độ: ${widget.mode}',
              ),

              const SizedBox(height: 10),

              Text(
                'Lượt đi: ${redTurn ? "Quân đỏ" : "Quân đen"}',

                style: TextStyle(
                  color: redTurn
                      ? Colors.redAccent
                      : Colors.white,

                  fontWeight: FontWeight.bold,
                ),
              ),

              const SizedBox(height: 10),

              Text(
                'Quân đỏ còn lại: $redCount',
              ),

              const SizedBox(height: 8),

              Text(
                'Quân đen còn lại: $blackCount',
              ),
            ],
          ),
        ),

        const SizedBox(height: 12),

        panel(
          'Lịch sử nước đi',

          SizedBox(
            height: 140,

            child: history.isEmpty
                ? const Center(
                    child: Text(
                      'Chưa có nước đi',

                      style: TextStyle(
                        color: AppTheme.muted,
                      ),
                    ),
                  )
                : ListView.builder(
                    reverse: true,

                    itemCount: history.length,

                    itemBuilder: (context, index) {
                      final i =
                          history.length - index - 1;

                      return Padding(
                        padding:
                            const EdgeInsets.all(6),

                        child: Text(
                          '${i + 1}. ${history[i]}',

                          style: const TextStyle(
                            fontSize: 12,
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ),

        const SizedBox(height: 14),

        OutlinedButton.icon(
          onPressed: history.isEmpty
              ? null
              : undoMove,

          icon: const Icon(Icons.undo),

          label: const Text('Hoàn tác'),
        ),

        const SizedBox(height: 10),

        ElevatedButton.icon(
          onPressed: resetGame,

          icon: const Icon(Icons.refresh),

          label: const Text('Chơi lại'),
        ),

        const SizedBox(height: 10),

        OutlinedButton.icon(
          onPressed: exitGame,

          icon: const Icon(Icons.exit_to_app),

          label: const Text('Thoát trận'),

          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.redAccent,
          ),
        ),

        const SizedBox(height: 14),

        const Text(
          'Chọn quân cờ, sau đó nhấn vào '
          'vị trí muốn di chuyển.',

          textAlign: TextAlign.center,

          style: TextStyle(
            color: AppTheme.muted,
            fontSize: 12,
          ),
        ),
      ],
    );
  }

  // Giao diện toàn bộ màn hình
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          onPressed: exitGame,

          icon: const Icon(
            Icons.arrow_back_rounded,
          ),
        ),

        title: Text(widget.mode),
      ),

      body: GameBackground(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final desktop =
                constraints.maxWidth >= 850;

            final boardWidth = math.min(
              500.0,

              math.min(
                math.max(
                  100.0,
                  (constraints.maxHeight - 175) * 0.9,
                ),

                math.max(
                  100.0,
                  constraints.maxWidth -
                      (desktop ? 380 : 32),
                ),
              ),
            );

            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),

              child: Center(
                child: desktop
                    ? Row(
                        mainAxisAlignment:
                            MainAxisAlignment.center,

                        crossAxisAlignment:
                            CrossAxisAlignment.start,

                        children: [
                          SizedBox(
                            width: boardWidth,
                            child: gameBoard(),
                          ),

                          const SizedBox(width: 24),

                          SizedBox(
                            width: 300,
                            child: sidePanel(),
                          ),
                        ],
                      )

                    : Column(
                        children: [
                          SizedBox(
                            width: boardWidth,
                            child: gameBoard(),
                          ),

                          const SizedBox(height: 20),

                          ConstrainedBox(
                            constraints:
                                const BoxConstraints(
                              maxWidth: 500,
                            ),

                            child: sidePanel(),
                          ),
                        ],
                      ),
              ),
            );
          },
        ),
      ),
    );
  }
}
