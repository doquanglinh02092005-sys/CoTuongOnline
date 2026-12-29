namespace CoTuong.Logic.Chess;

// Tọa độ theo MC-14: hàng 1-10 từ trên xuống, cột 1-9 từ trái sang phải. Đen ở trên, Đỏ ở dưới.
public enum Side { Red, Black }

public enum PieceType { General, Advisor, Elephant, Horse, Chariot, Cannon, Soldier }

public readonly record struct Piece(Side Side, PieceType Type);

public readonly record struct Position(int Row, int Col)
{
    public bool IsOnBoard => Row is >= 1 and <= 10 && Col is >= 1 and <= 9;
}

public sealed class Board
{
    private readonly Piece?[,] _cells = new Piece?[10, 9];

    public Piece? this[Position p]
    {
        get => _cells[p.Row - 1, p.Col - 1];
        set => _cells[p.Row - 1, p.Col - 1] = value;
    }

    public static Board Initial()
    {
        var board = new Board();
        PieceType[] back =
        {
            PieceType.Chariot, PieceType.Horse, PieceType.Elephant, PieceType.Advisor, PieceType.General,
            PieceType.Advisor, PieceType.Elephant, PieceType.Horse, PieceType.Chariot
        };
        foreach (var (side, backRow, cannonRow, soldierRow) in new[] { (Side.Black, 1, 3, 4), (Side.Red, 10, 8, 7) })
        {
            for (var col = 1; col <= 9; col++) board[new(backRow, col)] = new Piece(side, back[col - 1]);
            foreach (var col in new[] { 2, 8 }) board[new(cannonRow, col)] = new Piece(side, PieceType.Cannon);
            foreach (var col in new[] { 1, 3, 5, 7, 9 }) board[new(soldierRow, col)] = new Piece(side, PieceType.Soldier);
        }
        return board;
    }

    public Board Clone()
    {
        var copy = new Board();
        Array.Copy(_cells, copy._cells, _cells.Length);
        return copy;
    }

    public IEnumerable<(Position Position, Piece Piece)> Pieces()
    {
        for (var row = 1; row <= 10; row++)
            for (var col = 1; col <= 9; col++)
                if (_cells[row - 1, col - 1] is { } piece)
                    yield return (new Position(row, col), piece);
    }
}
