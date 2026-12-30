import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../game/game_controller.dart';
import '../services/active_game.dart';
import '../services/app_services.dart';
import '../services/realtime_hub.dart';
import '../services/room_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/call_buttons.dart';
import '../widgets/call_overlay.dart';
import '../widgets/chat_panel.dart';
import '../widgets/captured_pieces.dart';
import '../widgets/chess_board.dart';
import '../widgets/user_avatar.dart';

/// Màn hình ván đấu cho cả ba chế độ: hai người một máy, với máy và online.
class ChessScreen extends StatefulWidget {
  final String username;
  final String opponent;
  final String mode;
  final int minutes;

  /// Ván có sẵn (với máy hoặc khôi phục). null thì tạo ván hai người chơi.
  final LocalGameController? controller;

  /// Khác null khi chơi online trong phòng.
  final RoomController? room;

  const ChessScreen({
    super.key,
    required this.username,
    this.opponent = 'Đối thủ',
    this.mode = 'Hai người chơi',
    this.minutes = 10,
    this.controller,
  }) : room = null;

  ChessScreen.online({super.key, required RoomController this.room})
    : username = room.me,
      opponent = '',
      mode = 'Phòng ${room.room?.code ?? ''}',
      minutes = room.game!.minutes,
      controller = null;

  @override
  State<ChessScreen> createState() => _ChessScreenState();
}

class _ChessScreenState extends State<ChessScreen> {
  late final GameController game;
  final boardKey = GlobalKey();
  final topPlayerKey = GlobalKey();
  final bottomPlayerKey = GlobalKey();
  final drawOfferKey = GlobalKey();

  /// Khung cuộc gọi không được che các vùng này.
  late final avoidAreas = [
    boardKey,
    topPlayerKey,
    bottomPlayerKey,
    drawOfferKey,
  ];

  bool wasOver = false;
  bool lowTimeWarned = false;
  int seenMessages = 0;

  /// Vừa nối lại được, báo trong 2 giây.
  bool justReconnected = false;
  bool wasReady = true;
  Timer? reconnectedTimer;

  OnlineGameController? get online {
    final g = game;
    return g is OnlineGameController ? g : null;
  }

  LocalGameController? get local {
    final g = game;
    return g is LocalGameController ? g : null;
  }

  bool get vsBot => local?.vsBot ?? false;

  /// Bên nằm phía dưới bàn cờ.
  bool get bottomIsRed => game.mySide ?? true;

  bool get connected =>
      widget.room == null ||
      widget.room!.hub.status.value == HubStatus.connected;

  bool get syncing => widget.room?.syncing ?? false;

  bool get allowChat => widget.room?.room?.options.allowTextChat ?? false;

  int get unread => widget.room?.unreadAfter(seenMessages) ?? 0;

  @override
  void initState() {
    super.initState();
    final room = widget.room;
    game = room != null
        ? OnlineGameController(room)
        : widget.controller ??
              LocalGameController(
                minutes: widget.minutes,
                prefs: AppServices.instance.prefs,
                opponent: widget.opponent,
                mode: widget.mode,
              );
    seenMessages = room?.messages.length ?? 0;
    game.addListener(onGame);
    room?.addListener(onRoom);
    wasReady = connected && !syncing;
    // Ván đã kết thúc trong lúc mình rời đi thì hiện kết quả ngay.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) onGame();
    });
    AppServices.instance.call.avoidAreas.add(avoidAreas);
  }

  @override
  void dispose() {
    AppServices.instance.call.avoidAreas.remove(avoidAreas);
    reconnectedTimer?.cancel();
    widget.room?.removeListener(onRoom);
    game.removeListener(onGame);
    game.dispose();
    super.dispose();
  }

  void showMessage(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  void onRoom() {
    final ready = connected && !syncing;
    if (ready && !wasReady) {
      reconnectedTimer?.cancel();
      setState(() => justReconnected = true);
      reconnectedTimer = Timer(
        const Duration(seconds: 2),
        () => setState(() => justReconnected = false),
      );
    }
    wasReady = ready;
  }

  void onGame() {
    final error = game.error;
    if (error != null) showMessage(error);

    if (game.isOver && !wasOver) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && game.isOver) showResult();
      });
    }
    wasOver = game.isOver;

    // Mỗi ván với máy chỉ tính kết quả một lần, kể cả khi đi lại sau khi thua.
    final bot = local;
    if (bot != null && bot.vsBot && bot.isOver && !bot.counted) {
      bot.counted = true;
      AppServices.instance.games.addBotResult(
        bot.botLevel!,
        won: bot.result!.redWon == bot.humanIsRed,
      );
    }

    // Cảnh báo một lần khi đồng hồ của mình sắp hết.
    final side = game.mySide ?? game.redTurn;
    final low = !game.isOver && game.isLow(side);
    if (low && !lowTimeWarned && game.redTurn == side) {
      lowTimeWarned = true;
      showMessage('Sắp hết giờ! Còn dưới 30 giây.');
    } else if (!low) {
      lowTimeWarned = false;
    }
  }

  // ---------------------------------------------------------------- Hộp thoại

  Future<bool> confirm(
    String title,
    String content,
    String action, {
    bool danger = false,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(content),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Hủy'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: danger ? dangerStyle : null,
            child: Text(action),
          ),
        ],
      ),
    );
    return confirmed == true && mounted;
  }

  // Thông báo kết quả ván đấu
  Future<void> showResult() async {
    final result = game.result!;
    if (widget.room != null) ActiveGame.clear(AppServices.instance.prefs);
    final side = game.mySide;
    final (title, color) = result.redWon == null
        ? ('HÒA CỜ', AppTheme.gold)
        : side == null
        ? (result.redWon! ? 'ĐỎ THẮNG' : 'ĐEN THẮNG', AppTheme.gold)
        : result.redWon == side
        ? ('BẠN THẮNG', AppTheme.success)
        : ('BẠN THUA', AppTheme.danger);

    final leave = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: Icon(Icons.emoji_events, size: 52, color: color),
        title: Text(
          title,
          style: TextStyle(color: color, fontWeight: FontWeight.bold),
        ),
        content: Text(result.reasonText, textAlign: TextAlign.center),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Xem bàn cờ'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(widget.room == null ? 'Chơi lại' : 'Về phòng chờ'),
          ),
        ],
      ),
    );
    if (leave != true || !mounted) return;
    if (widget.room == null) {
      game.restart();
    } else {
      Navigator.pop(context);
    }
  }

  Future<void> resign() async {
    if (await confirm(
      'Bạn chắc chắn muốn đầu hàng?',
      'Ván sẽ kết thúc và bạn bị tính thua.',
      'Đầu hàng',
      danger: true,
    )) {
      game.resign();
    }
  }

  Future<void> offerDraw() async {
    if (await confirm(
      'Đề nghị hòa',
      'Gửi đề nghị hòa tới ${online!.opponent}?',
      'Gửi đề nghị',
    )) {
      online!.offerDraw();
    }
  }

  // Chơi lại
  Future<void> resetGame() async {
    if (game.moves.isEmpty ||
        game.isOver ||
        await confirm(
          'Chơi lại',
          'Ván hiện tại sẽ bị xóa. Bạn muốn chơi lại từ đầu?',
          'Chơi lại',
        )) {
      game.restart();
    }
  }

  // Lưu ván vào danh sách "Ván đã lưu"
  void saveGame() {
    final again = local!.savedId != null;
    AppServices.instance.games.save(local!);
    showMessage(
      again ? 'Đã cập nhật ván đã lưu.' : 'Đã lưu ván. Xem ở mục "Ván đã lưu".',
    );
  }

  // Hỏi khi thoát ván đang chơi trên máy; giữ ván thì chơi tiếp được sau
  Future<bool> confirmLeaveLocal() async {
    final choice = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Thoát trận'),
        content: const Text('Bạn có muốn thoát khỏi trận đấu?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Hủy'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, 'drop'),
            style: TextButton.styleFrom(foregroundColor: AppTheme.danger),
            child: const Text('Bỏ ván'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, 'keep'),
            child: Text(vsBot ? 'Để chơi tiếp sau' : 'Lưu và thoát'),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return false;
    // Máy có thể vừa đi nước kết thúc ván trong lúc hộp thoại đang mở.
    if (choice == 'keep' && !game.isOver) {
      final games = AppServices.instance.games;
      vsBot ? games.pause(local!) : games.save(local!);
    }
    return true;
  }

  // Xác nhận thoát trận
  Future<void> exitGame() async {
    final room = widget.room;
    if (room != null) {
      if (game.isOver) {
        Navigator.pop(context);
      } else if (await confirm(
        'Rời phòng khi đang đấu?',
        'Rời phòng lúc này được tính là đầu hàng và bạn bị tính thua.',
        'Rời phòng',
        danger: true,
      )) {
        await room.leaveRoom();
      }
      return;
    }

    final leaving =
        game.isOver ||
        (game.moves.isEmpty
            ? await confirm(
                'Thoát trận',
                'Bạn có muốn thoát khỏi trận đấu?',
                'Thoát',
              )
            : await confirmLeaveLocal());
    if (leaving) {
      if (!mounted) return;
      local!.discard();
      Navigator.pop(context);
    }
  }

  Future<void> openChat() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.surface,
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          16 + MediaQuery.viewInsetsOf(sheetContext).bottom,
        ),
        child: SizedBox(
          height: math.min(380, MediaQuery.sizeOf(sheetContext).height * 0.6),
          child: ChatPanel(room: widget.room!),
        ),
      ),
    );
    if (mounted) setState(() => seenMessages = widget.room!.messages.length);
  }

  // ---------------------------------------------------------------- Giao diện

  Widget clock(bool red) {
    final ms = game.msOf(red);
    final running = !game.isOver && game.redTurn == red;
    final low = game.isLow(red);
    final seconds = (ms / 1000).ceil();
    final text = game.unlimited
        ? 'Không giới hạn'
        : '${(seconds ~/ 60).toString().padLeft(2, '0')}:'
              '${(seconds % 60).toString().padLeft(2, '0')}';
    // Nhấp nháy theo giây khi sắp hết giờ.
    final blink = running && low && seconds.isOdd;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: blink
            ? const Color(0xFFB3392C)
            : low
            ? const Color(0xFF4A2320)
            : const Color(0xFF241C17),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: low
              ? AppTheme.danger
              : running
              ? AppTheme.gold
              : const Color(0xFF67513D),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (low) ...[
            const Icon(
              Icons.warning_amber_rounded,
              size: 17,
              color: Colors.orangeAccent,
              semanticLabel: 'Sắp hết giờ',
            ),
            const SizedBox(width: 4),
          ],
          Text(
            text,
            style: TextStyle(
              fontSize: game.unlimited ? 12 : 17,
              fontWeight: FontWeight.bold,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: running || low ? Colors.white : AppTheme.muted,
            ),
          ),
        ],
      ),
    );
  }

  // Thông tin người chơi
  Widget playerInfo(bool isRed) {
    final isBottom = isRed == bottomIsRed;
    final name = isBottom
        ? widget.username
        : online?.opponent ?? widget.opponent;
    final active = !game.isOver && game.redTurn == isRed;
    final offline = !isBottom && (online?.opponentOffline ?? false);
    final thinking = !isBottom && game.botThinking;

    final status = offline
        ? 'Mất kết nối, đang chờ...'
        : thinking
        ? 'Máy đang suy nghĩ…'
        : '${isRed ? "Quân đỏ" : "Quân đen"}${active ? " · Đang đi" : ""}';

    return Container(
      key: isBottom ? bottomPlayerKey : topPlayerKey,
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: active ? AppTheme.gold : AppTheme.border,
          width: active ? 2 : 1,
        ),
      ),
      child: Row(
        children: [
          UserAvatar(
            name: name,
            image: isBottom ? AppServices.instance.auth.user?.avatar : null,
            radius: 19,
            background: isRed
                ? const Color(0xFF9E241C)
                : const Color(0xFF29221C),
            foreground: Colors.white,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 3),
                Text(
                  status,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: offline
                        ? AppTheme.danger
                        : active
                        ? AppTheme.gold
                        : AppTheme.muted,
                  ),
                ),
              ],
            ),
          ),
          if (thinking)
            const Padding(
              padding: EdgeInsets.only(right: 10),
              child: SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          clock(isRed),
        ],
      ),
    );
  }

  // Khung chức năng
  Widget panel(String title, Widget child) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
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
          const SizedBox(height: 4),
          child,
        ],
      ),
    );
  }

  Widget board() {
    final selected = game.selected;
    return KeyedSubtree(
      key: boardKey,
      child: Stack(
        alignment: Alignment.center,
        children: [
          ChessBoard(
            pieces: game.shownPieces,
            selectedIndex: selected == null
                ? null
                : game.pieces.indexWhere(
                    (p) => p.row == selected.$1 && p.col == selected.$2,
                  ),
            legalTargets: game.legalTargets,
            lastMove: game.lastMove,
            hint: game.hint,
            checkedSide: game.checkedSide,
            flipped: !bottomIsRed,
            enabled: game.canMove && connected,
            movable: game.redTurn,
            onSquareTap: game.tapSquare,
          ),
          if (game.botThinking)
            const BoardNote('Máy đang suy nghĩ…')
          else if (syncing)
            const BoardNote('Đang tải lại ván đấu…'),
        ],
      ),
    );
  }

  static final dangerStyle = ElevatedButton.styleFrom(
    backgroundColor: const Color(0xFFB3392C),
    foregroundColor: Colors.white,
  );

  /// Dải chữ trên đầu bàn cờ: đang đến lượt ai, hoặc "Chiếu tướng!".
  Widget turnStrip() {
    final mine = game.mySide;
    final myTurn = mine == null || game.redTurn == mine;
    final text = game.isOver
        ? 'Ván đã kết thúc'
        : mine == null
        ? 'Đến lượt quân ${game.redTurn ? "đỏ" : "đen"}'
        : myTurn
        ? 'Đến lượt bạn'
        : 'Đến lượt đối thủ';
    return SizedBox(
      height: 28,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: Text(
              text,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: myTurn && !game.isOver ? AppTheme.gold : AppTheme.muted,
              ),
            ),
          ),
          if (game.checkedSide != null && !game.isOver)
            // Khóa theo số nước để mỗi lần chiếu hiệu ứng chạy lại.
            CheckBanner(key: ValueKey(game.moves.length)),
        ],
      ),
    );
  }

  Widget statusBanner(
    String text,
    Color color,
    Color background, {
    Widget? leading,
    Widget? action,
  }) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color),
      ),
      child: Row(
        children: [
          if (leading != null) ...[leading, const SizedBox(width: 8)],
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ),
          ?action,
        ],
      ),
    );
  }

  static String secondsText(int seconds) =>
      '${(seconds ~/ 60).toString().padLeft(2, '0')}:'
      '${(seconds % 60).toString().padLeft(2, '0')}';

  // Trạng thái mạng trong ván
  List<Widget> networkBanners() {
    const yellow = Color(0xFFF2C14E);
    const yellowBack = Color(0xFF423417);
    final hub = widget.room?.hub;
    if (hub != null && hub.status.value == HubStatus.failed) {
      return [
        statusBanner(
          'Không thể kết nối tới máy chủ.',
          Colors.white,
          const Color(0xFF4A2320),
          action: ElevatedButton(
            onPressed: hub.retry,
            style: ElevatedButton.styleFrom(minimumSize: const Size(0, 36)),
            child: const Text('Thử lại'),
          ),
        ),
      ];
    }
    if (!connected) {
      return [
        statusBanner(
          'Đang kết nối lại…',
          yellow,
          yellowBack,
          leading: const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2, color: yellow),
          ),
        ),
      ];
    }
    final o = online;
    return [
      if (justReconnected)
        statusBanner(
          'Đã kết nối lại',
          AppTheme.success,
          const Color(0xFF203A2A),
          leading: const Icon(Icons.wifi, size: 18, color: AppTheme.success),
        ),
      if (o != null && o.opponentOffline && !o.isOver)
        statusBanner(
          '${o.opponent} mất kết nối. '
          'Chờ thêm ${secondsText(o.opponentWaitSeconds)}, '
          'quá thời gian thì đối thủ bị xử thua.',
          yellow,
          yellowBack,
        ),
    ];
  }

  Widget infoPanel() {
    final redCount = game.pieces.where((p) => p.isRed).length;
    final turn = game.isOver
        ? 'Ván đấu đã kết thúc'
        : 'Lượt đi: ${game.redTurn ? "Quân đỏ" : "Quân đen"}';
    final mine = game.mySide;

    return panel(
      'Thông tin trận đấu',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Chế độ: ${widget.mode}'),
          const SizedBox(height: 8),
          Text(
            turn,
            style: TextStyle(
              color: game.redTurn ? Colors.redAccent : Colors.white,
              fontWeight: FontWeight.bold,
            ),
          ),
          if (mine != null && !game.isOver) ...[
            const SizedBox(height: 8),
            Text(
              game.redTurn == mine
                  ? 'Bạn có thể kéo hoặc bấm để đi quân'
                  : 'Bàn cờ khóa trong lượt của ${vsBot ? "máy" : "đối thủ"}',
              style: const TextStyle(color: AppTheme.muted, fontSize: 13),
            ),
          ],
          if (game.checkedSide != null && !game.isOver) ...[
            const SizedBox(height: 8),
            Text(
              'Tướng ${game.checkedSide! ? "đỏ" : "đen"} đang bị chiếu!',
              style: const TextStyle(
                color: AppTheme.danger,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text('Còn lại: Đỏ $redCount · Đen ${game.pieces.length - redCount}'),
        ],
      ),
    );
  }

  // Quân bị ăn của từng bên
  Widget capturedPanel() {
    return panel(
      'Quân bị ăn',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final red in [!bottomIsRed, bottomIsRed]) ...[
            CapturedPieces(red: red, pieces: game.capturedOf(red)),
            if (red != bottomIsRed) const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }

  Widget historyPanel() {
    final history = game.history;
    return panel(
      'Lịch sử nước đi',
      SizedBox(
        height: 120,
        child: history.isEmpty
            ? const Center(
                child: Text(
                  'Chưa có nước đi',
                  style: TextStyle(color: AppTheme.muted),
                ),
              )
            : ListView.builder(
                reverse: true,
                itemCount: history.length,
                itemBuilder: (context, index) {
                  final i = history.length - index - 1;
                  return Padding(
                    padding: const EdgeInsets.all(5),
                    child: Text(
                      '${i + 1}. ${history[i]}',
                      style: const TextStyle(fontSize: 12),
                    ),
                  );
                },
              ),
      ),
    );
  }

  Widget outlined(
    String label,
    IconData icon,
    VoidCallback? onPressed, {
    Color? color,
  }) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 19),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        foregroundColor: color,
        minimumSize: const Size(0, 44),
      ),
    );
  }

  Widget pair(Widget a, Widget b) => Row(
    children: [
      Expanded(child: a),
      const SizedBox(width: 10),
      Expanded(child: b),
    ],
  );

  List<Widget> actions() {
    final o = online;
    if (o != null) {
      final waitMoves = o.drawWaitMoves;
      final blocked = o.isOver || !connected || syncing;
      return [
        if (o.isOver) ...[
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.meeting_room_outlined),
            label: const Text('Về phòng chờ'),
          ),
          const SizedBox(height: 10),
        ],
        outlined(
          o.drawOfferedByMe ? 'Đang chờ đối thủ…' : 'Đề nghị hòa',
          Icons.handshake_outlined,
          blocked ||
                  waitMoves > 0 ||
                  o.drawOfferedByMe ||
                  o.drawOfferedByOpponent
              ? null
              : offerDraw,
        ),
        if (waitMoves > 0 && !o.drawOfferedByMe && !o.isOver)
          note('Đi thêm $waitMoves nước nữa mới đề nghị lại được'),
        const SizedBox(height: 10),
        ...resignButton(blocked: blocked),
        if (!o.isOver) ...[
          const SizedBox(height: 10),
          outlined('Rời phòng', Icons.exit_to_app, exitGame),
        ],
      ];
    }

    return [
      if (vsBot) ...[
        ...assistButtons(local!),
        const SizedBox(height: 10),
        ...resignButton(blocked: game.isOver),
      ] else
        outlined('Hoàn tác', Icons.undo, game.canUndo ? game.undo : null),
      const SizedBox(height: 10),
      outlined(
        'Lưu ván',
        Icons.bookmark_add_outlined,
        game.isOver || game.moves.isEmpty ? null : saveGame,
      ),
      const SizedBox(height: 10),
      ElevatedButton.icon(
        onPressed: resetGame,
        icon: const Icon(Icons.refresh),
        label: const Text('Chơi lại'),
      ),
      const SizedBox(height: 10),
      outlined(
        'Thoát trận',
        Icons.exit_to_app,
        exitGame,
        color: Colors.redAccent,
      ),
    ];
  }

  Widget note(String text) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: const TextStyle(color: AppTheme.muted, fontSize: 13),
    ),
  );

  List<Widget> resignButton({required bool blocked}) => [
    ElevatedButton.icon(
      onPressed: blocked ? null : resign,
      style: dangerStyle,
      icon: const Icon(Icons.flag_outlined, size: 19),
      label: const Text('Đầu hàng'),
    ),
    if (game.isOver) note('Ván đã kết thúc'),
  ];

  // Đi lại và gợi ý khi đấu với máy, kèm số lần còn lại và lý do nếu bị khóa
  List<Widget> assistButtons(LocalGameController bot) {
    String label(String name, int? left) =>
        '$name · ${left == null ? 'không giới hạn' : 'còn $left/${bot.botLevel!.assists}'}';
    final locked = bot.botLevel!.assists == 0;
    final reason = [
      if (locked)
        'Mức ${bot.botLevel!.label} không có đi lại và gợi ý'
      else ...[
        if (bot.undosLeft == 0) 'Đã hết lượt đi lại',
        if (bot.hintsLeft == 0) 'Đã hết lượt gợi ý',
      ],
    ].join(' · ');

    return [
      outlined(
        locked ? 'Đi lại' : label('Đi lại', bot.undosLeft),
        Icons.undo,
        bot.canUndo ? bot.undo : null,
      ),
      const SizedBox(height: 10),
      outlined(
        locked ? 'Gợi ý' : label('Gợi ý', bot.hintsLeft),
        Icons.lightbulb_outline,
        bot.canHint ? bot.requestHint : null,
      ),
      if (reason.isNotEmpty) note(reason),
    ];
  }

  // Bảng chức năng bên cạnh bàn cờ
  Widget sidePanel({required bool withChat}) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...actions(),
        if (withChat && allowChat) ...[
          const SizedBox(height: 12),
          ChatCard(room: widget.room!, height: 330),
        ],
        const SizedBox(height: 12),
        capturedPanel(),
        const SizedBox(height: 12),
        infoPanel(),
        const SizedBox(height: 12),
        historyPanel(),
      ],
    );
  }

  /// Popup trả lời đề nghị hòa; nằm ngoài bàn cờ và đồng hồ.
  Widget? drawOffer() {
    final o = online;
    if (o == null || !o.drawOfferedByOpponent || o.isOver) return null;
    return Container(
      key: drawOfferKey,
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.gold, width: 2),
        boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 12)],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${o.opponent} đề nghị hòa',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 2),
          Text(
            'Tự từ chối sau ${secondsText(o.drawOfferSeconds)}',
            style: const TextStyle(color: AppTheme.muted, fontSize: 13),
          ),
          const SizedBox(height: 10),
          pair(
            OutlinedButton(
              onPressed: connected ? () => o.answerDraw(false) : null,
              child: const Text('Từ chối'),
            ),
            ElevatedButton(
              onPressed: connected ? () => o.answerDraw(true) : null,
              style: ElevatedButton.styleFrom(minimumSize: const Size(0, 40)),
              child: const Text('Chấp nhận'),
            ),
          ),
        ],
      ),
    );
  }

  Widget layout(BoxConstraints constraints) {
    // Màn hình rộng: chừa sẵn cột bên phải cho khung cuộc gọi, để lúc gọi
    // khung không đè lên bàn cờ hay bảng chức năng.
    final callColumn =
        widget.room != null && constraints.maxWidth >= CallOverlay.wideScreen
        ? CallOverlay.columnWidth
        : 0.0;
    final width = constraints.maxWidth - callColumn;
    final offer = drawOffer();
    var height = constraints.maxHeight;
    final top = playerInfo(!bottomIsRed);
    final bottom = playerInfo(bottomIsRed);
    final isOnline = widget.room != null;

    // Điện thoại xoay ngang: bàn cờ chiếm hết chiều cao, còn lại ở bên cạnh.
    if (width > height && height < 480) {
      final boardWidth = math.min((height - 16) * 0.9, width * 0.55);
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: SizedBox(width: boardWidth, child: board()),
          ),
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(8),
                child: Column(
                  children: [
                    if (offer != null) ...[offer, const SizedBox(height: 8)],
                    ...networkBanners(),
                    turnStrip(),
                    top,
                    const SizedBox(height: 8),
                    bottom,
                    const SizedBox(height: 12),
                    sidePanel(withChat: false),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    }

    final desktop = width >= 850;
    // Màn hình hẹp: popup hòa nằm dưới cùng, bàn cờ thu lại nhường chỗ.
    final offerBelow = desktop ? null : offer;
    if (offerBelow != null) height -= 136;
    // Bàn cờ thu lại nhường chỗ cho thông báo mạng, để vẫn thấy cả hai đồng hồ.
    final banners = networkBanners();
    height -= 60 * banners.length;
    final boardWidth = math.min(
      560.0,
      math.min(
        math.max(240.0, (height - 203) * 0.9),
        width - (desktop ? 380 : 32),
      ),
    );
    final main = SizedBox(
      width: boardWidth,
      child: Column(
        children: [
          ...banners,
          top,
          turnStrip(),
          board(),
          const SizedBox(height: 8),
          bottom,
        ],
      ),
    );

    final page = SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 16, 16 + callColumn, 16),
      child: Center(
        child: desktop
            ? Row(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  main,
                  const SizedBox(width: 24),
                  SizedBox(
                    width: 300,
                    child: Column(
                      children: [
                        if (offer != null) ...[
                          offer,
                          const SizedBox(height: 12),
                        ],
                        sidePanel(withChat: isOnline),
                      ],
                    ),
                  ),
                ],
              )
            : Column(
                children: [
                  main,
                  const SizedBox(height: 16),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 500),
                    child: sidePanel(withChat: false),
                  ),
                ],
              ),
      ),
    );
    if (offerBelow == null) return page;
    return Column(
      children: [
        Expanded(child: page),
        Padding(padding: const EdgeInsets.all(8), child: offerBelow),
      ],
    );
  }

  // Giao diện toàn bộ màn hình
  @override
  Widget build(BuildContext context) {
    final room = widget.room;
    final size = MediaQuery.sizeOf(context);
    final chatInPanel = size.width >= 850 && size.height >= 536;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) exitGame();
      },
      child: ListenableBuilder(
        listenable: Listenable.merge([game, ?room]),
        builder: (context, _) => Scaffold(
          appBar: AppBar(
            leading: IconButton(
              onPressed: exitGame,
              icon: const Icon(Icons.arrow_back_rounded),
            ),
            title: Text(widget.mode),
            actions: [
              if (room != null) ...[
                if (room.room?.options.allowVideoChat ?? true)
                  CallButtons(
                    call: AppServices.instance.call,
                    enabled: connected && (room.room?.isFull ?? false),
                  ),
                if (!chatInPanel && allowChat)
                  IconButton(
                    onPressed: openChat,
                    tooltip: 'Trò chuyện',
                    icon: Badge(
                      isLabelVisible: unread > 0,
                      label: Text('$unread'),
                      child: const Icon(Icons.chat_bubble_outline),
                    ),
                  ),
                const SizedBox(width: 8),
              ],
            ],
          ),
          body: GameBackground(
            child: LayoutBuilder(
              builder: (context, constraints) => layout(constraints),
            ),
          ),
        ),
      ),
    );
  }
}

/// Chữ "Chiếu tướng!" hiện khoảng 2 giây trên đầu bàn cờ mỗi khi có chiếu.
class CheckBanner extends StatelessWidget {
  const CheckBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 2200),
        builder: (context, t, child) =>
            Opacity(opacity: t < 0.9 ? 1 : (1 - t) / 0.1, child: child),
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: const Color(0xFFB3392C),
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Text(
            'Chiếu tướng!',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}

/// Phủ mờ bàn cờ đang khóa kèm một dòng chữ ở giữa.
class BoardNote extends StatelessWidget {
  final String text;

  const BoardNote(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: IgnorePointer(
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: const Color(0x66F5E6C8),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              text,
              style: const TextStyle(
                color: Color(0xFF22303C),
                fontSize: 15,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
