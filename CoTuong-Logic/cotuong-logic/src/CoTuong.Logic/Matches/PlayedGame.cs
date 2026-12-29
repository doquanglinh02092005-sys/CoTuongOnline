using System.Text;
using CoTuong.Logic.Chess;

namespace CoTuong.Logic.Matches;

// Lý do kết thúc theo bảng của MC-72.
public enum EndReason { Checkmate, NoLegalMoves, Timeout, Resign, Disconnect, AgreedDraw, Repetition }

public sealed record MoveRecord(int Number, Side Side, PieceType Piece, Position From, Position To,
    PieceType? Captured, DateTimeOffset At, long? RedMs, long? BlackMs);

public sealed record GameResult(Side? Winner, EndReason Reason, DateTimeOffset EndedAt, int MoveCount);

public sealed record SquareDto(int Row, int Col, Side Side, PieceType Type);

// Bàn cờ + lịch sử nước đi. Đi lại toàn bộ lịch sử từ đầu cho ra đúng bàn cờ hiện tại.
public sealed class PlayedGame
{
    private readonly List<MoveRecord> _moves = new();
    private readonly Dictionary<string, int> _seen = new();

    public PlayedGame() => Count();

    public Game Game { get; } = new();
    public IReadOnlyList<MoveRecord> Moves => _moves;
    public Side Turn => Game.Turn;
    public bool InCheck => MoveRules.IsInCheck(Game.Board, Game.Turn);

    public static PlayedGame Replay(IEnumerable<MoveRecord> moves)
    {
        var game = new PlayedGame();
        foreach (var m in moves)
        {
            if (game.TryMove(m.Side, m.From, m.To, m.At, null) != MoveResult.Ok)
                throw new InvalidOperationException($"Lịch sử nước đi không hợp lệ ở nước {m.Number}");
            game._moves[^1] = m; // giữ nguyên đồng hồ đã lưu
        }
        return game;
    }

    public MoveResult TryMove(Side side, Position from, Position to, DateTimeOffset now, GameClock? clock)
    {
        var piece = from.IsOnBoard ? Game.Board[from] : null;
        var target = to.IsOnBoard ? Game.Board[to] : null;
        var result = Game.TryMove(side, from, to);
        if (result != MoveResult.Ok) return result;
        clock?.Start(Game.Turn, now); // dừng giờ bên vừa đi, chạy giờ bên kia
        _moves.Add(new MoveRecord(_moves.Count + 1, side, piece!.Value.Type, from, to, target?.Type, now,
            clock?.Remaining(Side.Red, now), clock?.Remaining(Side.Black, now)));
        Count();
        return MoveResult.Ok;
    }

    // Kết quả theo thế cờ sau nước vừa đi; null nếu ván còn tiếp.
    public (Side? Winner, EndReason Reason)? Verdict()
    {
        if (!MoveRules.LegalMoves(Game.Board, Game.Turn).Any())
            return (Opposite(Game.Turn), InCheck ? EndReason.Checkmate : EndReason.NoLegalMoves);
        // Lặp thế cờ 3 lần, cùng bên đến lượt thì hòa.
        return _seen[Key()] >= 3 ? (null, EndReason.Repetition) : null;
    }

    public IReadOnlyList<SquareDto> Squares() =>
        Game.Board.Pieces().Select(p => new SquareDto(p.Position.Row, p.Position.Col, p.Piece.Side, p.Piece.Type)).ToList();

    public static Side Opposite(Side side) => side == Side.Red ? Side.Black : Side.Red;

    private void Count()
    {
        var key = Key();
        _seen[key] = _seen.GetValueOrDefault(key) + 1;
    }

    private string Key()
    {
        var text = new StringBuilder().Append((int)Game.Turn);
        foreach (var (p, piece) in Game.Board.Pieces())
            text.Append('|').Append(p.Row).Append(',').Append(p.Col).Append(',').Append((int)piece.Side).Append((int)piece.Type);
        return text.ToString();
    }
}
