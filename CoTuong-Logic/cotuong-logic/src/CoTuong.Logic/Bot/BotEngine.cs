using System.Diagnostics;
using CoTuong.Logic.Chess;

namespace CoTuong.Logic.Bot;

public enum BotLevel { Easy, Medium, Hard }

public interface IBotEngine
{
    // Trả về nước hợp lệ, hoặc null nếu không còn nước đi.
    (Position From, Position To)? ChooseMove(Board board, Side side, BotLevel level, TimeSpan budget);
}

// Bộ chọn nước đơn giản (alpha-beta, tính giá trị quân) để API đấu máy chạy được.
// Thay bằng thuật toán của nhóm (MC-107, MC-120 đến MC-123) qua giao diện IBotEngine.
public sealed class SimpleBotEngine : IBotEngine
{
    private const int Mate = 1_000_000;
    private readonly Random _random;

    public SimpleBotEngine(Random? random = null) => _random = random ?? Random.Shared;

    public (Position From, Position To)? ChooseMove(Board board, Side side, BotLevel level, TimeSpan budget)
    {
        var moves = Ordered(board, side);
        if (moves.Count == 0) return null;
        var work = board.Clone();
        var clock = Stopwatch.StartNew();

        if (level == BotLevel.Easy)
        {
            // Nhìn trước 1 nước, chọn ngẫu nhiên trong các nước gần tốt nhất.
            var scored = moves.Select(m => (Move: m, Score: Try(work, m, () => Evaluate(work, side)))).ToList();
            var best = scored.Max(s => s.Score);
            var near = scored.Where(s => s.Score >= best - 100).ToList();
            return near[_random.Next(near.Count)].Move;
        }

        var maxDepth = level == BotLevel.Medium ? 3 : 5;
        var chosen = moves[0];
        for (var depth = 1; depth <= maxDepth; depth++) // đào sâu dần để luôn có sẵn đáp án
        {
            var alpha = -Mate * 2;
            (Position, Position)? bestAtDepth = null;
            foreach (var move in moves)
            {
                if (depth > 1 && clock.Elapsed >= budget) break;
                var score = Try(work, move, () => -Search(work, Opponent(side), depth - 1, 1, -Mate * 2, -alpha, clock, budget));
                if (depth > 1 && clock.Elapsed >= budget) break; // kết quả dở dang, bỏ
                if (score > alpha) { alpha = score; bestAtDepth = move; }
            }
            if (bestAtDepth is { } found)
            {
                chosen = found;
                moves.Remove(found);
                moves.Insert(0, found); // xét trước ở độ sâu sau
            }
            if (clock.Elapsed >= budget || alpha >= Mate - 100) break;
        }
        return chosen;
    }

    private int Search(Board board, Side side, int depth, int ply, int alpha, int beta, Stopwatch clock, TimeSpan budget)
    {
        if (depth == 0 || clock.Elapsed >= budget) return Evaluate(board, side);
        var moves = Ordered(board, side);
        if (moves.Count == 0) return -Mate + ply; // chiếu bí hoặc hết nước: thua
        foreach (var move in moves)
        {
            var score = Try(board, move, () => -Search(board, Opponent(side), depth - 1, ply + 1, -beta, -alpha, clock, budget));
            if (score >= beta) return beta;
            if (score > alpha) alpha = score;
        }
        return alpha;
    }

    // Xét nước ăn quân giá trị cao trước để cắt tỉa tốt hơn.
    private static List<(Position From, Position To)> Ordered(Board board, Side side) =>
        MoveRules.LegalMoves(board, side).ToList()
            .OrderByDescending(m => board[m.To] is { } target ? Value(target, m.To) : 0)
            .ToList();

    private static T Try<T>(Board board, (Position From, Position To) move, Func<T> body)
    {
        var moving = board[move.From];
        var captured = board[move.To];
        board[move.To] = moving;
        board[move.From] = null;
        try { return body(); }
        finally
        {
            board[move.From] = moving;
            board[move.To] = captured;
        }
    }

    private static int Evaluate(Board board, Side side)
    {
        var score = 0;
        foreach (var (position, piece) in board.Pieces())
            score += piece.Side == side ? Value(piece, position) : -Value(piece, position);
        return score;
    }

    private static int Value(Piece piece, Position at) => piece.Type switch
    {
        PieceType.General => 10_000,
        PieceType.Chariot => 900,
        PieceType.Cannon => 450,
        PieceType.Horse => 400,
        PieceType.Advisor or PieceType.Elephant => 200,
        // Tốt qua sông giá trị gấp đôi.
        _ => (piece.Side == Side.Red ? at.Row <= 5 : at.Row >= 6) ? 200 : 100
    };

    private static Side Opponent(Side side) => side == Side.Red ? Side.Black : Side.Red;
}
