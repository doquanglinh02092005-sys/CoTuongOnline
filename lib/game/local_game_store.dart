import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/chess_piece.dart';
import 'bot_engine.dart';
import 'game_controller.dart';
import 'xiangqi_rules.dart';

/// Một ván chơi trên máy đã cất lại để chơi tiếp.
class SavedGame {
  final String id;
  final DateTime savedAt;

  /// Dữ liệu từ [LocalGameController.toJson].
  final Map<String, dynamic> game;

  const SavedGame(this.id, this.savedAt, this.game);

  factory SavedGame.fromJson(Map<String, dynamic> json) => SavedGame(
    json['id'] as String,
    DateTime.parse(json['savedAt'] as String),
    json['game'] as Map<String, dynamic>,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'savedAt': savedAt.toIso8601String(),
    'game': game,
  };

  String get mode => game['mode'] as String;
  String get opponent => game['opponent'] as String;
  int get redMs => game['redMs'] as int;
  int get blackMs => game['blackMs'] as int;
  bool get vsBot => game['bot'] != null;

  /// Bàn cờ xoay theo bên người chơi cầm khi đấu với máy.
  bool get flipped => vsBot && !(game['humanIsRed'] as bool);

  List<Move> get moves => [
    for (final m in game['moves'] as List) Move.fromJson(m as List),
  ];

  List<ChessPiece> get pieces =>
      moves.fold(ChessPiece.initialPieces(), XiangqiRules.applyToPieces);
}

class BotRecord {
  final int wins;
  final int losses;

  const BotRecord(this.wins, this.losses);
}

/// Ván đã lưu, ván với máy đang dở và thống kê, tách riêng theo tài khoản.
/// Tất cả nằm trên máy người chơi, chưa đồng bộ lên máy chủ.
class LocalGameStore {
  final SharedPreferences prefs;
  final String username;

  const LocalGameStore(this.prefs, this.username);

  String get _savedKey => 'saved_games_$username';
  String get _pausedKey => 'bot_paused_$username';
  String get _statsKey => 'bot_stats_$username';

  /// Đọc và dựng dữ liệu; dữ liệu hỏng thì coi như không có.
  T? _read<T>(String key, T Function(Object? json) build) {
    final raw = prefs.getString(key);
    if (raw == null) return null;
    try {
      return build(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  // ------------------------------------------------------------- Ván đã lưu

  /// Ván mới lưu đứng trước.
  List<SavedGame> get saved =>
      _read(
        _savedKey,
        (json) => [
          for (final g in json! as List)
            SavedGame.fromJson(g as Map<String, dynamic>),
        ],
      ) ??
      const [];

  void _writeSaved(List<SavedGame> list) =>
      prefs.setString(_savedKey, jsonEncode(list));

  void save(LocalGameController game) {
    final now = DateTime.now();
    final id = game.savedId ??= '${now.microsecondsSinceEpoch}';
    _put(SavedGame(id, now, game.toJson()));
  }

  void _put(SavedGame game) => _writeSaved([
    game,
    for (final g in saved)
      if (g.id != game.id) g,
  ]);

  void delete(String id) => _writeSaved([
    for (final g in saved)
      if (g.id != id) g,
  ]);

  LocalGameController open(SavedGame game) =>
      LocalGameController.fromJson(game.game, prefs);

  // ------------------------------------------------------ Ván với máy đang dở

  SavedGame? get paused => _read(
    _pausedKey,
    (json) => SavedGame.fromJson(json! as Map<String, dynamic>),
  );

  /// Để ván lại chơi sau. Nếu đã có ván dở khác thì chuyển ván cũ sang danh
  /// sách đã lưu, không làm mất ván nào.
  void pause(LocalGameController game) {
    final old = paused;
    if (old != null) {
      _put(SavedGame(old.id, old.savedAt, {...old.game, 'savedId': old.id}));
    }
    final now = DateTime.now();
    final id = game.savedId ?? '${now.microsecondsSinceEpoch}';
    prefs.setString(_pausedKey, jsonEncode(SavedGame(id, now, game.toJson())));
  }

  LocalGameController? resumePaused() {
    final game = paused;
    prefs.remove(_pausedKey);
    return game == null ? null : open(game);
  }

  // --------------------------------------------------------------- Thống kê

  Map<BotLevel, BotRecord> get botStats {
    final json = _read(_statsKey, (json) => json! as Map<String, dynamic>);
    return {
      for (final level in BotLevel.values)
        level: switch (json?[level.name]) {
          [final int wins, final int losses] => BotRecord(wins, losses),
          _ => const BotRecord(0, 0),
        },
    };
  }

  void addBotResult(BotLevel level, {required bool won}) {
    final stats = botStats;
    final old = stats[level]!;
    stats[level] = BotRecord(
      old.wins + (won ? 1 : 0),
      old.losses + (won ? 0 : 1),
    );
    prefs.setString(
      _statsKey,
      jsonEncode({
        for (final MapEntry(:key, :value) in stats.entries)
          key.name: [value.wins, value.losses],
      }),
    );
  }
}
