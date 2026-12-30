import 'package:material_ui/material_ui.dart';

import '../models/chess_piece.dart';
import '../services/realtime_hub.dart';
import '../services/room_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/chess_board.dart';
import 'chess_screen.dart' show BoardNote;

/// Màn chờ sau khi tải lại trang (F5) giữa ván online: bàn cờ khóa cho tới khi
/// nhận đủ trạng thái từ máy chủ.
class RestoreGameScreen extends StatelessWidget {
  final RoomController room;
  final VoidCallback onCancel;

  const RestoreGameScreen({
    super.key,
    required this.room,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: const Text('Đang quay lại ván đấu'),
        ),
        body: GameBackground(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: ListenableBuilder(
                listenable: room,
                builder: (context, _) {
                  final failed = room.hub.status.value == HubStatus.failed;
                  return Column(
                    children: [
                      SizedBox(
                        width: 360,
                        child: Stack(
                          children: [
                            ChessBoard(
                              pieces: ChessPiece.initialPieces(),
                              enabled: false,
                              onSquareTap: (_, _) {},
                            ),
                            BoardNote(
                              failed
                                  ? 'Không thể kết nối tới máy chủ.'
                                  : 'Đang tải ván đấu…',
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (failed)
                        ElevatedButton(
                          onPressed: room.hub.retry,
                          child: const Text('Thử lại'),
                        ),
                      TextButton(
                        onPressed: onCancel,
                        child: const Text('Về trang chủ'),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
