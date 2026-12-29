import '../models/chess_models.dart';

class XiangqiBoard {
  static const int totalRows = 10;
  static const int totalCols = 9;
  static const int palaceMinCol = 3;
  static const int palaceMaxCol = 5;
  static const int blackPalaceMinRow = 0;
  static const int blackPalaceMaxRow = 2;
  static const int redPalaceMinRow = 7;
  static const int redPalaceMaxRow = 9;

  final List<List<BoardPiece?>> _grid;

  XiangqiBoard._(this._grid);

  factory XiangqiBoard.empty() {
    final grid = List<List<BoardPiece?>>.generate(
      totalRows,
      (_) => List<BoardPiece?>.filled(totalCols, null),
    );
    return XiangqiBoard._(grid);
  }

  factory XiangqiBoard.fromPieces(Iterable<BoardPiece> pieces) {
    final board = XiangqiBoard.empty();
    for (final piece in pieces) {
      if (!isWithinBounds(piece.row, piece.col)) {
        throw RangeError(
          'Piece position (${piece.row}, ${piece.col}) out of board bounds.',
        );
      }
      board._grid[piece.row][piece.col] = piece;
    }
    return board;
  }

  factory XiangqiBoard.initial() {
    const backRank = [
      PieceType.chariot,
      PieceType.horse,
      PieceType.elephant,
      PieceType.advisor,
      PieceType.general,
      PieceType.advisor,
      PieceType.elephant,
      PieceType.horse,
      PieceType.chariot,
    ];

    final pieces = <BoardPiece>[];

    for (var col = 0; col < totalCols; col++) {
      pieces.add(
        BoardPiece(
          type: backRank[col],
          side: ChessSide.black,
          row: 0,
          col: col,
        ),
      );
      pieces.add(
        BoardPiece(
          type: backRank[col],
          side: ChessSide.red,
          row: 9,
          col: col,
        ),
      );
    }

    for (final col in const [1, 7]) {
      pieces.add(
        BoardPiece(
          type: PieceType.cannon,
          side: ChessSide.black,
          row: 2,
          col: col,
        ),
      );
      pieces.add(
        BoardPiece(
          type: PieceType.cannon,
          side: ChessSide.red,
          row: 7,
          col: col,
        ),
      );
    }

    for (final col in const [0, 2, 4, 6, 8]) {
      pieces.add(
        BoardPiece(
          type: PieceType.soldier,
          side: ChessSide.black,
          row: 3,
          col: col,
        ),
      );
      pieces.add(
        BoardPiece(
          type: PieceType.soldier,
          side: ChessSide.red,
          row: 6,
          col: col,
        ),
      );
    }

    return XiangqiBoard.fromPieces(pieces);
  }

  static bool isWithinBounds(int row, int col) {
    return row >= 0 && row < totalRows && col >= 0 && col < totalCols;
  }

  static bool isInsidePalace(ChessSide side, int row, int col) {
    if (col < palaceMinCol || col > palaceMaxCol) {
      return false;
    }
    if (side == ChessSide.black) {
      return row >= blackPalaceMinRow && row <= blackPalaceMaxRow;
    }
    return row >= redPalaceMinRow && row <= redPalaceMaxRow;
  }

  BoardPiece? pieceAt(int row, int col) {
    if (!isWithinBounds(row, col)) {
      return null;
    }
    return _grid[row][col];
  }

  List<BoardPiece> get pieces {
    final result = <BoardPiece>[];
    for (var row = 0; row < totalRows; row++) {
      for (var col = 0; col < totalCols; col++) {
        final piece = _grid[row][col];
        if (piece != null) {
          result.add(piece);
        }
      }
    }
    return result;
  }

  List<BoardPiece> piecesOf(ChessSide side) {
    return pieces.where((piece) => piece.side == side).toList();
  }

  BoardPiece? findGeneral(ChessSide side) {
    final minRow = side == ChessSide.black ? blackPalaceMinRow : redPalaceMinRow;
    final maxRow = side == ChessSide.black ? blackPalaceMaxRow : redPalaceMaxRow;
    for (var row = minRow; row <= maxRow; row++) {
      for (var col = palaceMinCol; col <= palaceMaxCol; col++) {
        final piece = _grid[row][col];
        if (piece != null &&
            piece.side == side &&
            piece.type == PieceType.general) {
          return piece;
        }
      }
    }
    for (final piece in pieces) {
      if (piece.side == side && piece.type == PieceType.general) {
        return piece;
      }
    }
    return null;
  }

  /// Identifies this position together with the side to move.
  String positionKey(ChessSide turn) {
    final buffer = StringBuffer(turn.value);
    for (var row = 0; row < totalRows; row++) {
      for (var col = 0; col < totalCols; col++) {
        final piece = _grid[row][col];
        buffer.write(
          piece == null ? '.' : '${piece.side.name[0]}${piece.type.index}',
        );
      }
    }
    return buffer.toString();
  }

  XiangqiBoard clone() {
    final copy = List<List<BoardPiece?>>.generate(
      totalRows,
      (row) => List<BoardPiece?>.from(_grid[row]),
    );
    return XiangqiBoard._(copy);
  }

  XiangqiBoard applyMove(ChessMove move) {
    final next = clone();
    final source = next._grid[move.fromRow][move.fromCol];
    if (source == null) {
      throw StateError('No piece at (${move.fromRow}, ${move.fromCol}).');
    }
    next._grid[move.fromRow][move.fromCol] = null;
    next._grid[move.toRow][move.toCol] = source.moveTo(move.toRow, move.toCol);
    return next;
  }

  List<List<Map<String, dynamic>?>> toMatrixJson() {
    return List<List<Map<String, dynamic>?>>.generate(
      totalRows,
      (row) => List<Map<String, dynamic>?>.generate(
        totalCols,
        (col) => _grid[row][col]?.toJson(),
      ),
    );
  }

  Map<String, dynamic> toSnapshotJson() {
    final currentPieces = pieces;
    return {
      'rows': totalRows,
      'cols': totalCols,
      'riverBetweenRows': const [4, 5],
      'palaces': {
        'black': {
          'minRow': blackPalaceMinRow,
          'maxRow': blackPalaceMaxRow,
          'minCol': palaceMinCol,
          'maxCol': palaceMaxCol,
        },
        'red': {
          'minRow': redPalaceMinRow,
          'maxRow': redPalaceMaxRow,
          'minCol': palaceMinCol,
          'maxCol': palaceMaxCol,
        },
      },
      'pieceCount': currentPieces.length,
      'pieces': currentPieces.map((piece) => piece.toJson()).toList(),
      'matrix': toMatrixJson(),
    };
  }
}
