namespace CoTuong.Logic.Chess;

// Mã lý do từ chối (MC-75).
public enum MoveResult
{
    Ok,
    NotYourTurn,
    OutOfBoard,
    NoPiece,
    NotYourPiece,
    CaptureOwnPiece,
    IllegalPieceMove,
    GeneralsFacing,
    LeavesGeneralInCheck
}

public static class MoveRules
{
    public static MoveResult Validate(Board board, Side turn, Side player, Position from, Position to)
    {
        if (player != turn) return MoveResult.NotYourTurn;
        if (!from.IsOnBoard || !to.IsOnBoard) return MoveResult.OutOfBoard;
        if (board[from] is not { } piece) return MoveResult.NoPiece;
        if (piece.Side != player) return MoveResult.NotYourPiece;
        if (board[to] is { } target && target.Side == player) return MoveResult.CaptureOwnPiece;
        if (!IsPieceMove(board, from, to)) return MoveResult.IllegalPieceMove;

        var after = board.Clone();
        after[to] = piece;
        after[from] = null;
        if (GeneralsFacing(after)) return MoveResult.GeneralsFacing;
        return IsInCheck(after, player) ? MoveResult.LeavesGeneralInCheck : MoveResult.Ok;
    }

    public static IEnumerable<(Position From, Position To)> LegalMoves(Board board, Side side)
    {
        foreach (var (from, piece) in board.Pieces().ToList())
        {
            if (piece.Side != side) continue;
            for (var row = 1; row <= 10; row++)
                for (var col = 1; col <= 9; col++)
                {
                    var to = new Position(row, col);
                    if (Validate(board, side, side, from, to) == MoveResult.Ok) yield return (from, to);
                }
        }
    }

    public static bool IsInCheck(Board board, Side side)
    {
        if (FindGeneral(board, side) is not { } general) return false;
        foreach (var (from, piece) in board.Pieces())
            if (piece.Side != side && IsPieceMove(board, from, general))
                return true;
        return false;
    }

    public static bool GeneralsFacing(Board board)
    {
        if (FindGeneral(board, Side.Red) is not { } red || FindGeneral(board, Side.Black) is not { } black)
            return false;
        return red.Col == black.Col && CountBetween(board, red, black) == 0;
    }

    // Chỉ xét cách đi và quân cản; luật an toàn của Tướng nằm ở Validate.
    private static bool IsPieceMove(Board board, Position from, Position to)
    {
        var piece = board[from]!.Value;
        int dr = to.Row - from.Row, dc = to.Col - from.Col;
        int ar = Math.Abs(dr), ac = Math.Abs(dc);
        if (ar + ac == 0) return false;

        return piece.Type switch
        {
            PieceType.General => ar + ac == 1 && InPalace(to, piece.Side),
            PieceType.Advisor => ar == 1 && ac == 1 && InPalace(to, piece.Side),
            // Tượng: chéo đúng 2, không qua sông, không bị cản mắt (MC-24)
            PieceType.Elephant => ar == 2 && ac == 2 && OnOwnSide(to, piece.Side)
                && board[new(from.Row + dr / 2, from.Col + dc / 2)] is null,
            // Mã: chữ L, không bị cản chân (MC-23)
            PieceType.Horse => (ar == 2 && ac == 1 && board[new(from.Row + dr / 2, from.Col)] is null)
                || (ar == 1 && ac == 2 && board[new(from.Row, from.Col + dc / 2)] is null),
            // Xe: đường thẳng, không nhảy qua quân (MC-25)
            PieceType.Chariot => (dr == 0 || dc == 0) && CountBetween(board, from, to) == 0,
            // Pháo: đi như Xe; ăn quân cần đúng 1 ngòi (MC-26)
            PieceType.Cannon => (dr == 0 || dc == 0)
                && CountBetween(board, from, to) == (board[to] is null ? 0 : 1),
            // Tốt: tiến 1; qua sông được đi ngang; không lùi (MC-27)
            PieceType.Soldier => (dc == 0 && dr == (piece.Side == Side.Red ? -1 : 1))
                || (dr == 0 && ac == 1 && !OnOwnSide(from, piece.Side)),
            _ => false
        };
    }

    private static int CountBetween(Board board, Position a, Position b)
    {
        int stepRow = Math.Sign(b.Row - a.Row), stepCol = Math.Sign(b.Col - a.Col), count = 0;
        for (var p = new Position(a.Row + stepRow, a.Col + stepCol); p != b; p = new(p.Row + stepRow, p.Col + stepCol))
            if (board[p] is not null) count++;
        return count;
    }

    private static Position? FindGeneral(Board board, Side side)
    {
        var (first, last) = side == Side.Red ? (8, 10) : (1, 3);
        for (var row = first; row <= last; row++)
            for (var col = 4; col <= 6; col++)
                if (board[new(row, col)] is { Type: PieceType.General } g && g.Side == side)
                    return new Position(row, col);
        return null;
    }

    private static bool InPalace(Position p, Side side) =>
        p.Col is >= 4 and <= 6 && (side == Side.Red ? p.Row >= 8 : p.Row <= 3);

    private static bool OnOwnSide(Position p, Side side) => side == Side.Red ? p.Row >= 6 : p.Row <= 5;
}
