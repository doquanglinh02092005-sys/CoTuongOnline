namespace CoTuong.Logic.Chess;

// Luân phiên lượt đi và ăn quân (MC-80).
public sealed class Game
{
    private readonly object _sync = new();
    private readonly List<Piece> _captured = new();

    public Game() : this(Board.Initial(), Side.Red) { }

    public Game(Board board, Side turn)
    {
        Board = board;
        Turn = turn;
    }

    public Board Board { get; }
    public Side Turn { get; private set; }
    public IReadOnlyList<Piece> Captured => _captured;
    public (Position From, Position To)? LastMove { get; private set; }
    public int MoveCount { get; private set; }

    public MoveResult TryMove(Side player, Position from, Position to)
    {
        lock (_sync) // hai nước tới cùng lúc được xử lý lần lượt
        {
            var result = MoveRules.Validate(Board, Turn, player, from, to);
            if (result != MoveResult.Ok) return result;

            if (Board[to] is { } captured) _captured.Add(captured);
            Board[to] = Board[from];
            Board[from] = null;
            LastMove = (from, to);
            MoveCount++;
            Turn = Turn == Side.Red ? Side.Black : Side.Red;
            return MoveResult.Ok;
        }
    }
}
