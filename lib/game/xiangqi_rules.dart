import '../models/chess_piece.dart';

/// Một nước đi từ ô (fromRow, fromCol) đến ô (toRow, toCol).
class Move {
  final int fromRow;
  final int fromCol;
  final int toRow;
  final int toCol;

  const Move(this.fromRow, this.fromCol, this.toRow, this.toCol);

  Move.fromIndex(int from, int to) : this(from ~/ 9, from % 9, to ~/ 9, to % 9);

  factory Move.fromJson(List<dynamic> json) => Move(
    (json[0] as num).toInt(),
    (json[1] as num).toInt(),
    (json[2] as num).toInt(),
    (json[3] as num).toInt(),
  );

  int get from => fromRow * 9 + fromCol;
  int get to => toRow * 9 + toCol;

  List<int> toJson() => [fromRow, fromCol, toRow, toCol];

  @override
  bool operator ==(Object other) =>
      other is Move && other.from == from && other.to == to;

  @override
  int get hashCode => from * 90 + to;

  @override
  String toString() => '($fromRow,$fromCol)->($toRow,$toCol)';
}

/// Loại quân. Trên mảng bàn cờ, quân đỏ mang số dương, quân đen mang số âm.
abstract final class PieceType {
  static const king = 1;
  static const advisor = 2;
  static const elephant = 3;
  static const horse = 4;
  static const rook = 5;
  static const cannon = 6;
  static const pawn = 7;
}

const _typeOfName = {
  '帥': PieceType.king,
  '將': PieceType.king,
  '仕': PieceType.advisor,
  '士': PieceType.advisor,
  '相': PieceType.elephant,
  '象': PieceType.elephant,
  '傌': PieceType.horse,
  '馬': PieceType.horse,
  '俥': PieceType.rook,
  '車': PieceType.rook,
  '炮': PieceType.cannon,
  '砲': PieceType.cannon,
  '兵': PieceType.pawn,
  '卒': PieceType.pawn,
};

/// Luật cờ tướng trên mảng 90 ô (hàng 0 là phía quân đen).
///
/// Giao diện dùng để tô sáng nước hợp lệ và báo chiếu tướng. Khi chơi online,
/// máy chủ vẫn là nơi quyết định nước đi có được chấp nhận hay không.
abstract final class XiangqiRules {
  static const _orthogonal = [(-1, 0), (1, 0), (0, -1), (0, 1)];
  static const _diagonal = [(-1, -1), (-1, 1), (1, -1), (1, 1)];

  static List<int> toBoard(List<ChessPiece> pieces) {
    final board = List<int>.filled(90, 0);
    for (final p in pieces) {
      final type = _typeOfName[p.name]!;
      board[p.row * 9 + p.col] = p.isRed ? type : -type;
    }
    return board;
  }

  static List<ChessPiece> applyToPieces(List<ChessPiece> pieces, Move move) {
    return [
      for (final p in pieces)
        if (p.row == move.fromRow && p.col == move.fromCol)
          p.moveTo(move.toRow, move.toCol)
        else if (!(p.row == move.toRow && p.col == move.toCol))
          p,
    ];
  }

  static bool _inside(int row, int col) =>
      row >= 0 && row < 10 && col >= 0 && col < 9;

  static bool _inPalace(int row, int col, bool red) =>
      col >= 3 &&
      col <= 5 &&
      (red ? row >= 7 && row <= 9 : row >= 0 && row <= 2);

  /// Các ô quân tại [from] đi tới được, chưa xét việc tự để Tướng bị chiếu.
  static List<int> pseudoTargets(List<int> board, int from) {
    final piece = board[from];
    final red = piece > 0;
    final row = from ~/ 9;
    final col = from % 9;
    final result = <int>[];

    void addIfFree(int r, int c) {
      if (!_inside(r, c)) return;
      final target = board[r * 9 + c];
      if (target == 0 || (target > 0) != red) result.add(r * 9 + c);
    }

    switch (piece.abs()) {
      case PieceType.king:
        for (final (dr, dc) in _orthogonal) {
          if (_inPalace(row + dr, col + dc, red)) addIfFree(row + dr, col + dc);
        }
      case PieceType.advisor:
        for (final (dr, dc) in _diagonal) {
          if (_inPalace(row + dr, col + dc, red)) addIfFree(row + dr, col + dc);
        }
      case PieceType.elephant:
        for (final (dr, dc) in _diagonal) {
          final r = row + dr * 2;
          final c = col + dc * 2;
          final ownSide = red ? r >= 5 : r <= 4;
          if (_inside(r, c) &&
              ownSide &&
              board[(row + dr) * 9 + col + dc] == 0) {
            addIfFree(r, c);
          }
        }
      case PieceType.horse:
        for (final (dr, dc) in _orthogonal) {
          if (!_inside(row + dr, col + dc) ||
              board[(row + dr) * 9 + col + dc] != 0) {
            continue;
          }
          if (dr != 0) {
            addIfFree(row + dr * 2, col - 1);
            addIfFree(row + dr * 2, col + 1);
          } else {
            addIfFree(row - 1, col + dc * 2);
            addIfFree(row + 1, col + dc * 2);
          }
        }
      case PieceType.rook:
      case PieceType.cannon:
        final cannon = piece.abs() == PieceType.cannon;
        for (final (dr, dc) in _orthogonal) {
          var r = row + dr;
          var c = col + dc;
          while (_inside(r, c) && board[r * 9 + c] == 0) {
            result.add(r * 9 + c);
            r += dr;
            c += dc;
          }
          if (cannon) {
            r += dr;
            c += dc;
            while (_inside(r, c) && board[r * 9 + c] == 0) {
              r += dr;
              c += dc;
            }
          }
          if (_inside(r, c)) addIfFree(r, c);
        }
      case PieceType.pawn:
        final forward = red ? -1 : 1;
        addIfFree(row + forward, col);
        if (red ? row <= 4 : row >= 5) {
          addIfFree(row, col - 1);
          addIfFree(row, col + 1);
        }
    }
    return result;
  }

  /// Vị trí Tướng, hoặc -1 nếu không còn.
  static int kingIndex(List<int> board, bool red) =>
      board.indexOf(red ? PieceType.king : -PieceType.king);

  static bool isInCheck(List<int> board, bool red) {
    final king = kingIndex(board, red);
    if (king < 0) return true;

    // Hai Tướng đối mặt trên cùng một cột.
    final other = kingIndex(board, !red);
    if (other >= 0 && other % 9 == king % 9) {
      final step = other > king ? 9 : -9;
      var i = king + step;
      while (i != other && board[i] == 0) {
        i += step;
      }
      if (i == other) return true;
    }

    for (var i = 0; i < 90; i++) {
      final piece = board[i];
      if (piece == 0 || (piece > 0) == red) continue;
      if (pseudoTargets(board, i).contains(king)) return true;
    }
    return false;
  }

  static List<int> legalTargets(List<int> board, int from) {
    final piece = board[from];
    if (piece == 0) return const [];

    return pseudoTargets(board, from).where((to) {
      final captured = board[to];
      board[to] = piece;
      board[from] = 0;
      final safe = !isInCheck(board, piece > 0);
      board[from] = piece;
      board[to] = captured;
      return safe;
    }).toList();
  }

  static const _howToMove = {
    PieceType.king: 'Tướng chỉ đi thẳng 1 ô trong cung.',
    PieceType.advisor: 'Sĩ chỉ đi chéo 1 ô trong cung.',
    PieceType.elephant: 'Tượng đi chéo 2 ô, không qua sông, không bị cản.',
    PieceType.horse: 'Mã đi hình chữ L và không bị cản chân.',
    PieceType.rook: 'Xe đi thẳng, không nhảy qua quân khác.',
    PieceType.cannon: 'Pháo đi thẳng, muốn ăn phải nhảy qua đúng 1 quân.',
    PieceType.pawn: 'Tốt tiến 1 ô, qua sông mới được đi ngang.',
  };

  /// Giải thích vì sao quân tại [from] không đi tới [to] được.
  static String whyIllegal(List<int> board, int from, int to) {
    if (!pseudoTargets(board, from).contains(to)) {
      return _howToMove[board[from].abs()]!;
    }
    return isInCheck(board, board[from] > 0)
        ? 'Tướng đang bị chiếu, phải cứu Tướng trước.'
        : 'Đi như vậy Tướng của bạn sẽ bị chiếu.';
  }

  static List<Move> legalMoves(List<int> board, bool red) => [
    for (var i = 0; i < 90; i++)
      if (board[i] != 0 && (board[i] > 0) == red)
        for (final to in legalTargets(board, i)) Move.fromIndex(i, to),
  ];

  /// Hết nước đi là thua, dù có đang bị chiếu hay không.
  static bool hasLegalMove(List<int> board, bool red) {
    for (var i = 0; i < 90; i++) {
      if (board[i] != 0 &&
          (board[i] > 0) == red &&
          legalTargets(board, i).isNotEmpty) {
        return true;
      }
    }
    return false;
  }
}
