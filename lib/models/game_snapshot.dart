import '../game/xiangqi_rules.dart';

/// Toàn bộ trạng thái một ván đấu. Bàn cờ được dựng lại từ danh sách nước đi,
/// nên chỉ cần gói này là đủ để tải lại ván sau khi F5 hoặc mất mạng.
class GameSnapshot {
  final String gameId;
  final String red;
  final String black;
  final int minutes;
  final List<Move> moves;
  final int redMs;
  final int blackMs;

  /// null khi ván còn đang chơi; 'red', 'black' hoặc 'draw' khi đã kết thúc.
  final String? result;

  /// Lý do kết thúc: checkmate, timeout, resign, draw, left.
  final String? reason;

  /// Tên người đang đề nghị hòa, null nếu không có.
  final String? drawOfferFrom;

  final List<String> offline;

  const GameSnapshot({
    required this.gameId,
    required this.red,
    required this.black,
    required this.minutes,
    required this.moves,
    required this.redMs,
    required this.blackMs,
    this.result,
    this.reason,
    this.drawOfferFrom,
    this.offline = const [],
  });

  bool get redTurn => moves.length.isEven;

  factory GameSnapshot.fromJson(Map<String, dynamic> json) => GameSnapshot(
    gameId: json['gameId'] as String,
    red: json['red'] as String,
    black: json['black'] as String,
    minutes: (json['minutes'] as num).toInt(),
    moves: [for (final m in json['moves'] as List) Move.fromJson(m as List)],
    redMs: (json['redMs'] as num).toInt(),
    blackMs: (json['blackMs'] as num).toInt(),
    result: json['result'] as String?,
    reason: json['reason'] as String?,
    drawOfferFrom: json['drawOfferFrom'] as String?,
    offline: [
      for (final u in json['offline'] as List? ?? const []) u as String,
    ],
  );

  Map<String, dynamic> toJson() => {
    'gameId': gameId,
    'red': red,
    'black': black,
    'minutes': minutes,
    'moves': [for (final m in moves) m.toJson()],
    'redMs': redMs,
    'blackMs': blackMs,
    'result': result,
    'reason': reason,
    'drawOfferFrom': drawOfferFrom,
    'offline': offline,
  };
}
