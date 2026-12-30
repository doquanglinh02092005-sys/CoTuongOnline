import 'dart:math';

import 'xiangqi_rules.dart';

enum BotLevel {
  easy('Dễ', 'Đi lại, gợi ý không giới hạn', 1, null),
  medium('Trung bình', '3 lần đi lại, 3 lần gợi ý', 2, 3),
  hard('Khó', 'Không có đi lại, gợi ý', 3, 0);

  final String label;
  final String description;
  final int depth;

  /// Số lần đi lại và số lần gợi ý mỗi ván (đếm riêng); null là không giới hạn.
  final int? assists;

  const BotLevel(this.label, this.description, this.depth, this.assists);
}

/// Nơi giao diện hỏi nước đi của máy và nước gợi ý.
///
/// Nếu nhóm có Bot trên máy chủ, chỉ cần viết một lớp khác theo interface này.
abstract interface class BotEngine {
  Future<Move?> chooseMove(List<int> board, bool red, BotLevel level);
}

/// Bot chạy ngay trên máy người chơi (alpha-beta độ sâu thấp).
class LocalBotEngine implements BotEngine {
  final Random _random;

  /// Máy nghĩ tối đa 5 giây mỗi nước, chừa một chút để giao diện kịp vẽ.
  static const maxThinkMs = 4500;
  Stopwatch _thinking = Stopwatch();

  LocalBotEngine([Random? random]) : _random = random ?? Random();

  bool get _outOfTime => _thinking.elapsedMilliseconds > maxThinkMs;

  // Không dùng phép dịch bit cho số âm: trên web kết quả thành số dương.
  static const _infinity = 1000000000;
  static const _values = [0, 10000, 20, 20, 40, 90, 45, 10];

  @override
  Future<Move?> chooseMove(List<int> board, bool red, BotLevel level) async {
    final work = List<int>.of(board);
    final moves = XiangqiRules.legalMoves(work, red)..shuffle(_random);
    if (moves.isEmpty) return null;
    if (level == BotLevel.easy && _random.nextInt(3) == 0) return moves.first;

    _sortByCapture(work, moves);

    Move best = moves.first;
    var bestScore = -_infinity;
    // Mức dễ không tính thêm các nước ăn quân ở cuối nên hay sơ hở.
    final captureDepth = level == BotLevel.easy ? 0 : 4;
    final watch = Stopwatch()..start();
    final total = Stopwatch()..start();

    for (final move in moves) {
      _thinking = total;
      final captured = _make(work, move);
      final score = -_search(
        work,
        !red,
        level.depth - 1,
        -_infinity,
        -bestScore,
        captureDepth,
      );
      _unmake(work, move, captured);
      // Hết giờ giữa chừng thì điểm nước này chưa tính xong, bỏ qua.
      if (_outOfTime) break;

      if (score > bestScore) {
        bestScore = score;
        best = move;
      }
      // Nhường luồng giao diện để đồng hồ và hiệu ứng không bị đứng.
      if (watch.elapsedMilliseconds > 12) {
        await Future<void>.delayed(Duration.zero);
        watch.reset();
      }
    }
    return best;
  }

  int _search(
    List<int> board,
    bool red,
    int depth,
    int alpha,
    int beta,
    int captureDepth,
  ) {
    if (XiangqiRules.kingIndex(board, red) < 0) return -100000 - depth;
    if (depth <= 0) return _settle(board, red, alpha, beta, captureDepth);

    final moves = [
      for (var i = 0; i < 90; i++)
        if (board[i] != 0 && (board[i] > 0) == red)
          for (final to in XiangqiRules.pseudoTargets(board, i))
            Move.fromIndex(i, to),
    ];
    _sortByCapture(board, moves);

    var best = -_infinity;
    for (final move in moves) {
      final captured = _make(board, move);
      final score = -_search(
        board,
        !red,
        depth - 1,
        -beta,
        -alpha,
        captureDepth,
      );
      _unmake(board, move, captured);
      best = max(best, score);
      alpha = max(alpha, score);
      if (alpha >= beta || _outOfTime) break;
    }
    return best;
  }

  /// Tính tiếp các nước ăn quân cho đến khi yên, để không đổi lỗ quân chỉ vì
  /// chưa nhìn thấy nước ăn lại.
  int _settle(List<int> board, bool red, int alpha, int beta, int depth) {
    if (XiangqiRules.kingIndex(board, red) < 0) return -100000;
    var best = _evaluate(board, red);
    if (depth == 0 || best >= beta) return best;

    final captures = [
      for (var i = 0; i < 90; i++)
        if (board[i] != 0 && (board[i] > 0) == red)
          for (final to in XiangqiRules.pseudoTargets(board, i))
            if (board[to] != 0) Move.fromIndex(i, to),
    ];
    _sortByCapture(board, captures);

    for (final move in captures) {
      alpha = max(alpha, best);
      if (alpha >= beta) break;
      final captured = _make(board, move);
      best = max(best, -_settle(board, !red, -beta, -alpha, depth - 1));
      _unmake(board, move, captured);
    }
    return best;
  }

  int _make(List<int> board, Move move) {
    final captured = board[move.to];
    board[move.to] = board[move.from];
    board[move.from] = 0;
    return captured;
  }

  void _unmake(List<int> board, Move move, int captured) {
    board[move.from] = board[move.to];
    board[move.to] = captured;
  }

  void _sortByCapture(List<int> board, List<Move> moves) {
    moves.sort(
      (a, b) =>
          _values[board[b.to].abs()].compareTo(_values[board[a.to].abs()]),
    );
  }

  int _evaluate(List<int> board, bool red) {
    var score = 0;
    for (var i = 0; i < 90; i++) {
      final piece = board[i];
      if (piece == 0) continue;
      final row = i ~/ 9;
      final col = i % 9;
      final isRed = piece > 0;
      final advance = isRed ? 9 - row : row;

      var value = _values[piece.abs()] * 10;
      switch (piece.abs()) {
        case PieceType.pawn:
          if (advance >= 5 && advance < 9) {
            value += 80 + (4 - (col - 4).abs()) * 8;
          }
        case PieceType.horse:
        case PieceType.rook:
        case PieceType.cannon:
          value += (4 - (col - 4).abs()) * 3 + (advance > 0 ? 12 : 0);
      }
      score += isRed == red ? value : -value;
    }
    return score;
  }
}
