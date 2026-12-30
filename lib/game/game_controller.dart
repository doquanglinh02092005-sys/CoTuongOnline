import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/chess_piece.dart';
import '../models/game_snapshot.dart';
import '../services/hub_contract.dart';
import '../services/room_controller.dart';
import 'bot_engine.dart';
import 'xiangqi_rules.dart';

/// Kết quả ván đấu; [redWon] là null khi hòa.
class GameResult {
  final bool? redWon;
  final String reason;

  const GameResult(this.redWon, this.reason);

  String get reasonText => switch (reason) {
    'checkmate' => 'Chiếu bí',
    'stalemate' => 'Hết nước đi',
    'timeout' => 'Hết giờ',
    'resign' => 'Đầu hàng',
    'draw' => 'Hai bên đồng ý hòa',
    'left' => 'Đối thủ rời trận',
    'disconnect' => 'Mất kết nối quá thời gian chờ',
    _ => 'Ván đấu kết thúc',
  };
}

/// Trạng thái ván cờ dùng chung cho mọi chế độ chơi.
abstract class GameController extends ChangeNotifier {
  static const lowTimeMs = 30000;

  /// Số phút mỗi bên, 0 là không giới hạn.
  final int minutes;

  List<ChessPiece> pieces = ChessPiece.initialPieces();
  List<Move> moves = [];
  List<String> history = [];

  int redMs;
  int blackMs;
  GameResult? result;

  (int, int)? selected;
  Set<int> legalTargets = const {};
  Move? hint;

  /// Lỗi vừa xảy ra (nước đi sai luật, máy chủ từ chối), chỉ có giá trị trong
  /// lúc báo cho người nghe.
  String? error;

  /// Bên đang bị chiếu: true là đỏ, false là đen, null là không ai.
  bool? checkedSide;

  Timer? _ticker;
  DateTime _lastTick = DateTime.now();

  GameController(this.minutes)
    : redMs = minutes * 60000,
      blackMs = minutes * 60000 {
    _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) => _tick());
  }

  bool get redTurn => moves.length.isEven;
  bool get unlimited => minutes == 0;

  /// Còn dưới 30 giây.
  bool isLow(bool red) => !unlimited && msOf(red) < lowTimeMs;

  /// Quân trên bàn cờ, kể cả nước đang chờ máy chủ xác nhận.
  List<ChessPiece> get shownPieces => pieces;
  bool get isOver => result != null;
  Move? get lastMove => moves.isEmpty ? null : moves.last;

  /// Bên mình cầm: true là đỏ, false là đen, null là cầm cả hai bên.
  bool? get mySide => null;

  /// Có được chạm bàn cờ lúc này không.
  bool get canMove => !isOver && (mySide == null || mySide == redTurn);

  bool get canUndo => false;
  bool get canHint => false;
  bool get botThinking => false;

  ChessPiece? pieceAt(int row, int col) {
    for (final p in pieces) {
      if (p.row == row && p.col == col) return p;
    }
    return null;
  }

  /// Các quân của một bên đã bị ăn, theo thứ tự Tướng, Sĩ, Tượng... đến Tốt.
  List<ChessPiece> capturedOf(bool red) {
    final alive = [
      for (final p in pieces)
        if (p.isRed == red) p.name,
    ];
    return [
      for (final p in ChessPiece.initialPieces())
        if (p.isRed == red && !alive.remove(p.name)) p,
    ];
  }

  @protected
  void report(String message) {
    error = message;
    if (hasListeners) notifyListeners();
    error = null;
  }

  int msOf(bool red) => red ? redMs : blackMs;

  void _tick() {
    final now = DateTime.now();
    final elapsed = now.difference(_lastTick).inMilliseconds;
    _lastTick = now;
    if (isOver) return;
    if (!unlimited) {
      if (redTurn) {
        redMs = (redMs - elapsed).clamp(0, redMs);
      } else {
        blackMs = (blackMs - elapsed).clamp(0, blackMs);
      }
      if (msOf(redTurn) == 0) onTimeout();
    }
    notifyListeners();
  }

  @protected
  void onTimeout() => finish(GameResult(!redTurn, 'timeout'));

  void tapSquare(int row, int col) {
    if (!canMove) return;
    final piece = pieceAt(row, col);
    final from = selected;

    if (from != null && legalTargets.contains(row * 9 + col)) {
      clearSelection();
      playMove(Move(from.$1, from.$2, row, col));
      return;
    }

    final ownPiece = piece != null && piece.isRed == redTurn;
    if (from != null && !ownPiece) {
      // Vẫn giữ quân đang chọn để người chơi thử ô khác.
      final illegal = XiangqiRules.whyIllegal(
        XiangqiRules.toBoard(pieces),
        from.$1 * 9 + from.$2,
        row * 9 + col,
      );
      report('Nước đi sai luật: $illegal');
      return;
    }
    if (piece != null && !ownPiece) {
      report('Đang là lượt của quân ${redTurn ? "đỏ" : "đen"}.');
      return;
    }

    if (ownPiece && from != (row, col)) {
      selected = (row, col);
      legalTargets = XiangqiRules.legalTargets(
        XiangqiRules.toBoard(pieces),
        row * 9 + col,
      ).toSet();
    } else {
      clearSelection();
    }
    notifyListeners();
  }

  @protected
  void clearSelection() {
    selected = null;
    legalTargets = const {};
  }

  /// Người chơi vừa chọn một nước hợp lệ.
  @protected
  void playMove(Move move);

  @protected
  void applyMove(Move move) {
    final piece = pieceAt(move.fromRow, move.fromCol)!;
    final captured = pieceAt(move.toRow, move.toCol);
    final text =
        '${redTurn ? "Đỏ" : "Đen"}: ${piece.name} '
        '(${move.fromCol + 1},${move.fromRow + 1})'
        ' → (${move.toCol + 1},${move.toRow + 1})';
    history = [
      ...history,
      captured == null ? text : '$text - Ăn ${captured.name}',
    ];
    pieces = XiangqiRules.applyToPieces(pieces, move);
    moves = [...moves, move];
    hint = null;
    checkedSide = XiangqiRules.isInCheck(XiangqiRules.toBoard(pieces), redTurn)
        ? redTurn
        : null;
  }

  /// Dựng lại bàn cờ từ danh sách nước đi.
  @protected
  void replay(List<Move> list) {
    pieces = ChessPiece.initialPieces();
    moves = [];
    history = [];
    checkedSide = null;
    hint = null;
    clearSelection();
    for (final m in list) {
      applyMove(m);
    }
  }

  @protected
  void finish(GameResult value) {
    if (isOver) return;
    result = value;
    clearSelection();
    hint = null;
    notifyListeners();
  }

  @protected
  void syncClock(int red, int black, DateTime at) {
    redMs = red;
    blackMs = black;
    _lastTick = at;
  }

  void resign();
  void undo() {}
  Future<void> requestHint() async {}
  void restart() {}

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }
}

/// Ván chơi trên một máy: hai người hoặc với máy. Tự lưu để F5 không mất ván.
class LocalGameController extends GameController {
  static const _storageKey = 'local_game';

  final SharedPreferences? prefs;

  /// null nghĩa là hai người chơi.
  final BotLevel? botLevel;
  final bool humanIsRed;
  final String opponent;
  final String mode;
  final BotEngine _engine;

  /// Đồng hồ trước mỗi nước, để hoàn tác trả lại đúng thời gian.
  final _clocks = <(int, int)>[];

  bool _thinking = false;
  bool _hinting = false;
  bool _disposed = false;
  int _generation = 0;
  int _saveTick = 0;

  /// Mã trong danh sách ván đã lưu, để lưu lại lần sau thì ghi đè.
  String? savedId;

  int undosUsed = 0;
  int hintsUsed = 0;

  /// Kết quả ván này đã được tính vào thống kê chưa.
  bool counted = false;

  LocalGameController({
    required int minutes,
    this.prefs,
    this.botLevel,
    this.humanIsRed = true,
    this.opponent = 'Đối thủ',
    this.mode = 'Hai người chơi',
    BotEngine? engine,
  }) : _engine = engine ?? LocalBotEngine(),
       super(minutes) {
    _save();
    _askBot();
  }

  /// Đọc ván đang dở, null nếu không có.
  static LocalGameController? restore(
    SharedPreferences prefs, {
    BotEngine? engine,
  }) {
    final raw = prefs.getString(_storageKey);
    if (raw == null) return null;
    try {
      return fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
        prefs,
        engine: engine,
      );
    } catch (_) {
      prefs.remove(_storageKey);
      return null;
    }
  }

  /// Dựng lại ván từ [toJson] và chơi tiếp ngay.
  static LocalGameController fromJson(
    Map<String, dynamic> json,
    SharedPreferences prefs, {
    BotEngine? engine,
  }) {
    final level = json['bot'] as String?;
    final game = LocalGameController(
      minutes: json['minutes'] as int,
      prefs: prefs,
      botLevel: level == null ? null : BotLevel.values.byName(level),
      humanIsRed: json['humanIsRed'] as bool,
      opponent: json['opponent'] as String,
      mode: json['mode'] as String,
      engine: engine,
    );
    game.savedId = json['savedId'] as String?;
    game.counted = json['counted'] as bool? ?? false;
    game.undosUsed = json['undosUsed'] as int? ?? 0;
    game.hintsUsed = json['hintsUsed'] as int? ?? 0;
    game._generation++;
    game._thinking = false;
    game.replay([
      for (final m in json['moves'] as List) Move.fromJson(m as List),
    ]);
    game._clocks.addAll([
      for (final c in json['clocks'] as List)
        ((c as List)[0] as int, c[1] as int),
    ]);
    game.syncClock(
      json['redMs'] as int,
      json['blackMs'] as int,
      DateTime.now(),
    );
    game._save();
    game._askBot();
    return game;
  }

  static void clear(SharedPreferences prefs) => prefs.remove(_storageKey);

  bool get vsBot => botLevel != null;

  @override
  bool? get mySide => vsBot ? humanIsRed : null;

  @override
  bool get botThinking => _thinking;

  /// Số lần còn lại; null là không giới hạn.
  int? get undosLeft => _left(undosUsed);
  int? get hintsLeft => _left(hintsUsed);

  int? _left(int used) {
    final limit = botLevel?.assists;
    return limit == null ? null : (limit - used).clamp(0, limit);
  }

  @override
  bool get canUndo =>
      !_thinking &&
      undosLeft != 0 &&
      moves.length >= (vsBot ? (humanIsRed ? 2 : 3) : 1);

  @override
  bool get canHint => canMove && !_hinting && hint == null && hintsLeft != 0;

  @override
  void _tick() {
    super._tick();
    if (++_saveTick % 8 == 0) _save();
  }

  @override
  void playMove(Move move) {
    _commit(move);
    _askBot();
  }

  void _commit(Move move) {
    _clocks.add((redMs, blackMs));
    applyMove(move);
    if (!XiangqiRules.hasLegalMove(XiangqiRules.toBoard(pieces), redTurn)) {
      finish(
        GameResult(!redTurn, checkedSide == null ? 'stalemate' : 'checkmate'),
      );
    }
    _save();
    notifyListeners();
  }

  Future<void> _askBot() async {
    if (!vsBot || isOver || redTurn == humanIsRed) return;
    final generation = ++_generation;
    _thinking = true;
    notifyListeners();
    // Máy đi quá nhanh thì người chơi không kịp thấy nước vừa đi.
    final pause = Future<void>.delayed(const Duration(milliseconds: 700));
    final move = await _engine.chooseMove(
      XiangqiRules.toBoard(pieces),
      redTurn,
      botLevel!,
    );
    await pause;
    if (_disposed || generation != _generation) return;
    _thinking = false;
    if (move != null && !isOver) _commit(move);
    notifyListeners();
  }

  @override
  Future<void> requestHint() async {
    if (!canHint) return;
    _hinting = true;
    notifyListeners();
    final at = moves;
    final move = await _engine.chooseMove(
      XiangqiRules.toBoard(pieces),
      redTurn,
      BotLevel.hard,
    );
    if (_disposed) return;
    _hinting = false;
    // Đã đi nước khác trong lúc chờ thì bỏ gợi ý và không tính lượt.
    if (move != null && identical(moves, at) && !isOver) {
      hint = move;
      hintsUsed++;
      _save();
    }
    notifyListeners();
  }

  @override
  void undo() {
    if (!canUndo) return;
    // Với máy: lùi về lượt của người chơi (thường là hai nước).
    final count = vsBot && redTurn == humanIsRed ? 2 : 1;
    final keep = moves.length - count;
    final clock = _clocks[keep];
    _clocks.removeRange(keep, _clocks.length);
    result = null;
    undosUsed++;
    replay(moves.sublist(0, keep));
    syncClock(clock.$1, clock.$2, DateTime.now());
    _save();
    notifyListeners();
  }

  @override
  void resign() => finish(GameResult(!(mySide ?? redTurn), 'resign'));

  @override
  void restart() {
    _generation++;
    _thinking = false;
    result = null;
    _clocks.clear();
    savedId = null;
    counted = false;
    undosUsed = 0;
    hintsUsed = 0;
    replay(const []);
    syncClock(minutes * 60000, minutes * 60000, DateTime.now());
    _save();
    notifyListeners();
    _askBot();
  }

  @override
  void finish(GameResult value) {
    super.finish(value);
    _generation++;
    _thinking = false;
    _save();
  }

  void _save() {
    final prefs = this.prefs;
    if (prefs == null || _disposed) return;
    if (isOver) {
      prefs.remove(_storageKey);
      return;
    }
    prefs.setString(_storageKey, jsonEncode(toJson()));
  }

  Map<String, dynamic> toJson() => {
    'minutes': minutes,
    'bot': botLevel?.name,
    'humanIsRed': humanIsRed,
    'opponent': opponent,
    'mode': mode,
    'moves': [for (final m in moves) m.toJson()],
    'clocks': [
      for (final c in _clocks) [c.$1, c.$2],
    ],
    'redMs': redMs,
    'blackMs': blackMs,
    'savedId': savedId,
    'counted': counted,
    'undosUsed': undosUsed,
    'hintsUsed': hintsUsed,
  };

  /// Người chơi chủ động thoát trận, không khôi phục nữa.
  void discard() {
    _disposed = true;
    prefs?.remove(_storageKey);
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Ván online: máy chủ giữ trạng thái, giao diện chỉ hiển thị và gửi yêu cầu.
class OnlineGameController extends GameController {
  final RoomController room;

  /// Nước vừa gửi, chờ máy chủ xác nhận; khóa bàn cờ trong lúc chờ.
  Move? _pending;
  Timer? _confirmTimer;
  GameSnapshot _snapshot;

  OnlineGameController(this.room)
    : _snapshot = room.game!,
      super(room.game!.minutes) {
    _load(room.game!);
    room.addListener(_onRoom);
  }

  String get opponent =>
      _snapshot.red == room.me ? _snapshot.black : _snapshot.red;

  bool get opponentOffline => _snapshot.offline.contains(opponent);

  /// Số giây còn lại, tính từ lúc nhận gói dữ liệu gần nhất.
  int _secondsLeft(int ms) {
    final passed = DateTime.now().difference(room.gameReceivedAt);
    return ((ms - passed.inMilliseconds) / 1000).ceil().clamp(0, 3600);
  }

  /// Số giây chờ đối thủ nối lại trước khi bị xử thua.
  int get opponentWaitSeconds => _secondsLeft(_snapshot.waitMs[opponent] ?? 0);

  /// Số giây trước khi đề nghị hòa tự bị từ chối.
  int get drawOfferSeconds => _secondsLeft(_snapshot.drawOfferMs);

  /// Phải đi thêm bao nhiêu nước nữa mới được đề nghị hòa lại.
  int get drawWaitMoves => _snapshot.drawWaitMoves[room.me] ?? 0;

  bool get drawOfferedByMe => _snapshot.drawOfferFrom == room.me;
  bool get drawOfferedByOpponent => _snapshot.drawOfferFrom == opponent;

  @override
  bool? get mySide => _snapshot.red == room.me;

  @override
  bool get canMove => super.canMove && _pending == null && !room.syncing;

  @override
  List<ChessPiece> get shownPieces {
    final move = _pending;
    return move == null ? pieces : XiangqiRules.applyToPieces(pieces, move);
  }

  void _onRoom() {
    final snapshot = room.game;
    if (snapshot == null || identical(snapshot, _snapshot)) {
      // Trạng thái đang tải của phòng cũng khóa bàn cờ.
      notifyListeners();
      return;
    }
    _load(snapshot);
    notifyListeners();
  }

  void _load(GameSnapshot snapshot) {
    final sameMoves =
        snapshot.gameId == _snapshot.gameId &&
        listEquals(snapshot.moves, moves);
    _snapshot = snapshot;
    if (!sameMoves) {
      _clearPending();
      final n = moves.length;
      if (snapshot.moves.length == n + 1 &&
          listEquals(snapshot.moves.sublist(0, n), moves)) {
        clearSelection();
        applyMove(snapshot.moves.last);
      } else {
        replay(snapshot.moves);
      }
    }
    syncClock(snapshot.redMs, snapshot.blackMs, room.gameReceivedAt);
    if (snapshot.result == null) {
      result = null;
    } else {
      _clearPending();
      clearSelection();
      result = GameResult(
        snapshot.result == 'draw' ? null : snapshot.result == 'red',
        snapshot.reason ?? '',
      );
    }
  }

  /// Hết giờ do máy chủ kết luận.
  @override
  void onTimeout() {}

  void _clearPending() {
    _pending = null;
    _confirmTimer?.cancel();
  }

  @override
  void playMove(Move move) {
    _pending = move;
    notifyListeners();
    _send(move);
  }

  Future<void> _send(Move move) async {
    final accepted = await _call(HubMethod.makeMove, move.toJson());
    if (!identical(_pending, move)) return;
    if (!accepted) {
      // Bị từ chối: quân trở về chỗ cũ.
      _clearPending();
      if (hasListeners) notifyListeners();
      return;
    }
    // Máy chủ đã nhận nhưng chưa thấy bàn cờ mới thì hỏi lại trạng thái.
    _confirmTimer = Timer(const Duration(seconds: 3), () async {
      await room.syncState();
      if (!identical(_pending, move)) return;
      _clearPending();
      if (hasListeners) notifyListeners();
    });
  }

  /// Trả về false nếu máy chủ từ chối.
  Future<bool> _call(String method, [List<Object?> args = const []]) async {
    try {
      await room.hub.invoke(method, [_snapshot.gameId, ...args]);
      return true;
    } on Exception catch (e) {
      report('$e');
      return false;
    }
  }

  @override
  void resign() => _call(HubMethod.resign);

  void offerDraw() => _call(HubMethod.offerDraw);

  void answerDraw(bool accept) => _call(HubMethod.respondDraw, [accept]);

  @override
  void dispose() {
    _confirmTimer?.cancel();
    room.removeListener(_onRoom);
    super.dispose();
  }
}
