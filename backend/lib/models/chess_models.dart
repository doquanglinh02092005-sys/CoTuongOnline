enum ChessSide {
  red,
  black;

  String get value => name;

  bool get isRed => this == ChessSide.red;

  ChessSide get opposite =>
      this == ChessSide.red ? ChessSide.black : ChessSide.red;

  static ChessSide fromValue(String value) {
    return switch (value) {
      'red' => ChessSide.red,
      'black' => ChessSide.black,
      _ => throw ArgumentError.value(value, 'value', 'Invalid ChessSide'),
    };
  }
}

enum PieceType {
  general,
  advisor,
  elephant,
  horse,
  chariot,
  cannon,
  soldier;

  String get value => name;

  String labelFor(ChessSide side) {
    return switch ((this, side)) {
      (PieceType.general, ChessSide.red) => '帥',
      (PieceType.general, ChessSide.black) => '將',
      (PieceType.advisor, ChessSide.red) => '仕',
      (PieceType.advisor, ChessSide.black) => '士',
      (PieceType.elephant, ChessSide.red) => '相',
      (PieceType.elephant, ChessSide.black) => '象',
      (PieceType.horse, ChessSide.red) => '傌',
      (PieceType.horse, ChessSide.black) => '馬',
      (PieceType.chariot, ChessSide.red) => '俥',
      (PieceType.chariot, ChessSide.black) => '車',
      (PieceType.cannon, ChessSide.red) => '炮',
      (PieceType.cannon, ChessSide.black) => '砲',
      (PieceType.soldier, ChessSide.red) => '兵',
      (PieceType.soldier, ChessSide.black) => '卒',
    };
  }

  static PieceType fromValue(String value) {
    return PieceType.values.firstWhere(
      (item) => item.name == value,
      orElse: () =>
          throw ArgumentError.value(value, 'value', 'Invalid PieceType'),
    );
  }
}

class BoardPosition {
  final int row;
  final int col;

  const BoardPosition(this.row, this.col);

  Map<String, dynamic> toJson() => {'row': row, 'col': col};

  @override
  bool operator ==(Object other) {
    return other is BoardPosition && other.row == row && other.col == col;
  }

  @override
  int get hashCode => Object.hash(row, col);

  @override
  String toString() => '($row, $col)';
}

class BoardPiece {
  final PieceType type;
  final ChessSide side;
  final int row;
  final int col;

  const BoardPiece({
    required this.type,
    required this.side,
    required this.row,
    required this.col,
  });

  String get name => type.labelFor(side);

  bool get isRed => side.isRed;

  BoardPosition get position => BoardPosition(row, col);

  BoardPiece moveTo(int newRow, int newCol) {
    return BoardPiece(
      type: type,
      side: side,
      row: newRow,
      col: newCol,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'isRed': isRed,
      'side': side.value,
      'type': type.value,
      'row': row,
      'col': col,
    };
  }

  factory BoardPiece.fromJson(Map<String, dynamic> json) {
    return BoardPiece(
      type: PieceType.fromValue(json['type'] as String),
      side: ChessSide.fromValue(json['side'] as String),
      row: json['row'] as int,
      col: json['col'] as int,
    );
  }
}

class ChessMove {
  final int fromRow;
  final int fromCol;
  final int toRow;
  final int toCol;

  const ChessMove({
    required this.fromRow,
    required this.fromCol,
    required this.toRow,
    required this.toCol,
  });

  BoardPosition get from => BoardPosition(fromRow, fromCol);

  BoardPosition get to => BoardPosition(toRow, toCol);

  Map<String, dynamic> toJson() {
    return {
      'fromRow': fromRow,
      'fromCol': fromCol,
      'toRow': toRow,
      'toCol': toCol,
    };
  }
}
