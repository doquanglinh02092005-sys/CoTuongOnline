
class ChessPiece {
  final String name;
  final bool isRed;
  final int row;
  final int col;

  const ChessPiece({
    required this.name,
    required this.isRed,
    required this.row,
    required this.col,
  });

  ChessPiece moveTo(int newRow, int newCol) {
    return ChessPiece(
      name: name,
      isRed: isRed,
      row: newRow,
      col: newCol,
    );
  }

  // Khởi tạo 32 quân cờ
  static List<ChessPiece> initialPieces() {
    final pieces = <ChessPiece>[];

    const black = [
      '車', '馬', '象', '士', '將',
      '士', '象', '馬', '車',
    ];

    const red = [
      '俥', '傌', '相', '仕', '帥',
      '仕', '相', '傌', '俥',
    ];

    for (int col = 0; col < 9; col++) {
      pieces.add(
        ChessPiece(
          name: black[col],
          isRed: false,
          row: 0,
          col: col,
        ),
      );

      pieces.add(
        ChessPiece(
          name: red[col],
          isRed: true,
          row: 9,
          col: col,
        ),
      );
    }

    // Quân Pháo
    for (final col in [1, 7]) {
      pieces.add(
        ChessPiece(
          name: '砲',
          isRed: false,
          row: 2,
          col: col,
        ),
      );

      pieces.add(
        ChessPiece(
          name: '炮',
          isRed: true,
          row: 7,
          col: col,
        ),
      );
    }

    // Quân Tốt
    for (final col in [0, 2, 4, 6, 8]) {
      pieces.add(
        ChessPiece(
          name: '卒',
          isRed: false,
          row: 3,
          col: col,
        ),
      );

      pieces.add(
        ChessPiece(
          name: '兵',
          isRed: true,
          row: 6,
          col: col,
        ),
      );
    }

    return pieces;
  }
}

