using CoTuong.Logic.Chess;
using static CoTuong.Logic.Chess.MoveResult;
using static CoTuong.Logic.Chess.PieceType;
using static CoTuong.Logic.Chess.Side;
using static CoTuong.Logic.Tests.TestRunner;

namespace CoTuong.Logic.Tests;

public static class ChessTests
{
    // Mặc định: Tướng Đỏ (10,5), Tướng Đen (1,4) - không cùng cột.
    private static Board Setup(params (int Row, int Col, Side Side, PieceType Type)[] pieces)
    {
        var board = new Board();
        if (!pieces.Any(p => p is { Side: Red, Type: General })) board[new(10, 5)] = new Piece(Red, General);
        if (!pieces.Any(p => p is { Side: Black, Type: General })) board[new(1, 4)] = new Piece(Black, General);
        foreach (var p in pieces) board[new(p.Row, p.Col)] = new Piece(p.Side, p.Type);
        return board;
    }

    private static MoveResult Move(Board b, int fr, int fc, int tr, int tc) =>
        MoveRules.Validate(b, b[new(fr, fc)]!.Value.Side, b[new(fr, fc)]!.Value.Side, new(fr, fc), new(tr, tc));

    private static HashSet<(int, int)> Targets(Board b, int r, int c) =>
        MoveRules.LegalMoves(b, b[new(r, c)]!.Value.Side)
            .Where(m => m.From == new Position(r, c)).Select(m => (m.To.Row, m.To.Col)).ToHashSet();

    private static long Perft(Board b, Side side, int depth)
    {
        long nodes = 0;
        foreach (var (from, to) in MoveRules.LegalMoves(b, side))
        {
            if (depth == 1) { nodes++; continue; }
            var next = b.Clone();
            next[to] = next[from];
            next[from] = null;
            nodes += Perft(next, side == Red ? Black : Red, depth - 1);
        }
        return nodes;
    }

    public static void Run(TestRunner t)
    {
        t.Test("MC-14 bàn cờ ban đầu", () =>
        {
            var b = Board.Initial();
            Eq(32, b.Pieces().Count());
            Eq(new Piece(Black, General), b[new(1, 5)]!.Value);
            Eq(new Piece(Red, General), b[new(10, 5)]!.Value);
            Eq(new Piece(Red, Cannon), b[new(8, 2)]!.Value);
            Eq(new Piece(Black, Soldier), b[new(4, 9)]!.Value);
        });

        // Số nước hợp lệ chuẩn (perft) của cờ tướng tính từ thế khai cuộc.
        foreach (var (depth, expected) in new[] { (1, 44L), (2, 1920L), (3, 79666L) })
            t.Test($"perft {depth}", () => Eq(expected, Perft(Board.Initial(), Red, depth)));

        if (Environment.GetEnvironmentVariable("PERFT4") == "1")
            t.Test("perft 4", () => Eq(3290240L, Perft(Board.Initial(), Red, 4)));

        // ---- MC-23: Mã ----
        t.Test("MC-23 mã có 8 đích", () => Eq(8, Targets(Setup((8, 5, Red, Horse)), 8, 5).Count));
        t.Test("MC-23 cản chân mã", () =>
        {
            foreach (var (lr, lc, tr, tc) in new[] { (7, 5, 6, 4), (7, 5, 6, 6), (9, 5, 10, 4), (8, 4, 7, 3), (8, 6, 9, 7) })
                Eq(IllegalPieceMove, Move(Setup((8, 5, Red, Horse), (lr, lc, Black, Soldier)), 8, 5, tr, tc), $"chân ({lr},{lc})");
        });
        t.Test("MC-23 sai hình và ăn quân", () =>
        {
            var b = Setup((8, 5, Red, Horse), (6, 4, Black, Chariot));
            Eq(IllegalPieceMove, Move(b, 8, 5, 6, 5));
            Eq(Ok, Move(b, 8, 5, 6, 4));
        });
        t.Test("MC-23 không được hở Tướng", () =>
        {
            Eq(GeneralsFacing, Move(Setup((5, 5, Red, Horse), (1, 5, Black, General)), 5, 5, 3, 4));
            Eq(LeavesGeneralInCheck, Move(Setup((8, 5, Red, Horse), (3, 5, Black, Chariot)), 8, 5, 6, 4));
        });

        // ---- MC-24: Tượng ----
        foreach (var (side, row, col) in new[] { (Red, 10, 3), (Black, 1, 3) })
            t.Test($"MC-24 tượng {side} có đúng 7 vị trí", () =>
            {
                var seen = new HashSet<(int, int)> { (row, col) };
                var queue = new Queue<(int, int)>(seen);
                while (queue.TryDequeue(out var at))
                    foreach (var next in Targets(Setup((at.Item1, at.Item2, side, Elephant)), at.Item1, at.Item2))
                        if (seen.Add(next)) queue.Enqueue(next);
                Eq(7, seen.Count);
                True(seen.All(p => side == Red ? p.Item1 >= 6 : p.Item1 <= 5), "tượng qua sông");
            });
        t.Test("MC-24 sông, mắt tượng, nước sai, ăn quân", () =>
        {
            Eq(IllegalPieceMove, Move(Setup((6, 3, Red, Elephant)), 6, 3, 4, 5));
            Eq(IllegalPieceMove, Move(Setup((5, 3, Black, Elephant)), 5, 3, 7, 5));
            Eq(IllegalPieceMove, Move(Setup((10, 3, Red, Elephant), (9, 4, Black, Soldier)), 10, 3, 8, 5));
            Eq(IllegalPieceMove, Move(Setup((10, 3, Red, Elephant)), 10, 3, 9, 4));
            Eq(Ok, Move(Setup((10, 3, Red, Elephant), (8, 5, Black, Horse)), 10, 3, 8, 5));
        });
        t.Test("MC-24 không được hở Tướng", () =>
        {
            Eq(LeavesGeneralInCheck, Move(Setup((8, 5, Red, Elephant), (3, 5, Black, Chariot)), 8, 5, 6, 3));
            Eq(GeneralsFacing, Move(Setup((8, 5, Red, Elephant), (1, 5, Black, General)), 8, 5, 6, 3));
        });

        // ---- MC-25: Xe ----
        t.Test("MC-25 xe đi thẳng, không nhảy quân", () =>
        {
            var b = Setup((6, 5, Red, Chariot), (6, 3, Red, Soldier), (3, 5, Black, Soldier));
            Eq(Ok, Move(b, 6, 5, 6, 9));
            Eq(Ok, Move(b, 6, 5, 4, 5));
            Eq(Ok, Move(b, 6, 5, 3, 5));               // ăn quân đầu tiên
            Eq(IllegalPieceMove, Move(b, 6, 5, 2, 5)); // không nhảy qua
            Eq(IllegalPieceMove, Move(b, 6, 5, 6, 2)); // bị quân mình chặn
            Eq(IllegalPieceMove, Move(b, 6, 5, 5, 6)); // không đi chéo
            Eq(CaptureOwnPiece, Move(b, 6, 5, 6, 3));
        });
        t.Test("MC-25 không được hở Tướng", () =>
        {
            Eq(LeavesGeneralInCheck, Move(Setup((8, 5, Red, Chariot), (3, 5, Black, Chariot)), 8, 5, 8, 1));
            Eq(GeneralsFacing, Move(Setup((8, 5, Red, Chariot), (1, 5, Black, General)), 8, 5, 8, 1));
        });

        // ---- MC-26: Pháo ----
        t.Test("MC-26 pháo đi như xe khi không ăn", () =>
        {
            var b = Setup((8, 2, Red, Cannon), (5, 2, Red, Soldier));
            Eq(Ok, Move(b, 8, 2, 6, 2));
            Eq(Ok, Move(b, 8, 2, 8, 9));
            Eq(IllegalPieceMove, Move(b, 8, 2, 4, 2)); // nhảy qua vào ô trống
            Eq(IllegalPieceMove, Move(b, 8, 2, 7, 3));
        });
        t.Test("MC-26 pháo ăn với 0, 1, 2 ngòi", () =>
        {
            Eq(IllegalPieceMove, Move(Setup((8, 2, Red, Cannon), (3, 2, Black, Horse)), 8, 2, 3, 2));
            Eq(Ok, Move(Setup((8, 2, Red, Cannon), (3, 2, Black, Horse), (5, 2, Black, Soldier)), 8, 2, 3, 2));
            Eq(IllegalPieceMove, Move(Setup((8, 2, Red, Cannon), (3, 2, Black, Horse),
                (5, 2, Black, Soldier), (6, 2, Red, Soldier)), 8, 2, 3, 2));
        });
        t.Test("MC-26 an toàn Tướng", () =>
        {
            // quân mình đi vào làm ngòi cho Pháo địch
            Eq(LeavesGeneralInCheck, Move(Setup((8, 1, Red, Chariot), (3, 5, Black, Cannon)), 8, 1, 8, 5));
            // Pháo mình rời cột làm hai Tướng lộ mặt
            Eq(GeneralsFacing, Move(Setup((8, 5, Red, Cannon), (1, 5, Black, General)), 8, 5, 8, 1));
        });

        // ---- MC-27: Tốt / Binh ----
        t.Test("MC-27 tốt trước và sau khi qua sông", () =>
        {
            var cases = new (Side, int, int, int, int, MoveResult)[]
            {
                (Red, 7, 3, 6, 3, Ok), (Red, 7, 3, 7, 4, IllegalPieceMove), (Red, 7, 3, 8, 3, IllegalPieceMove),
                (Red, 7, 3, 5, 3, IllegalPieceMove), (Red, 5, 3, 4, 3, Ok), (Red, 5, 3, 5, 2, Ok),
                (Red, 5, 3, 5, 4, Ok), (Red, 5, 3, 6, 3, IllegalPieceMove), (Black, 4, 3, 5, 3, Ok),
                (Black, 4, 3, 4, 2, IllegalPieceMove), (Black, 4, 3, 3, 3, IllegalPieceMove),
                (Black, 6, 3, 6, 2, Ok), (Black, 6, 3, 5, 3, IllegalPieceMove)
            };
            foreach (var (side, fr, fc, tr, tc, expected) in cases)
                Eq(expected, Move(Setup((fr, fc, side, Soldier)), fr, fc, tr, tc), $"{side} ({fr},{fc})->({tr},{tc})");
        });
        t.Test("MC-27 ăn quân và an toàn Tướng", () =>
        {
            Eq(Ok, Move(Setup((5, 3, Red, Soldier), (5, 4, Black, Horse)), 5, 3, 5, 4));
            Eq(GeneralsFacing, Move(Setup((5, 5, Red, Soldier), (1, 5, Black, General)), 5, 5, 5, 4));
            Eq(LeavesGeneralInCheck, Move(Setup((5, 5, Red, Soldier), (3, 5, Black, Chariot)), 5, 5, 5, 4));
        });

        t.Test("đang bị chiếu chỉ nhận nước giải chiếu", () =>
        {
            var b = Setup((3, 5, Black, Chariot), (8, 1, Red, Chariot), (7, 9, Red, Soldier));
            True(MoveRules.IsInCheck(b, Red), "phải đang bị chiếu");
            Eq(LeavesGeneralInCheck, Move(b, 7, 9, 6, 9));
            Eq(Ok, Move(b, 8, 1, 8, 5)); // che Tướng
            Eq(Ok, Move(b, 10, 5, 10, 6));
        });

        // ---- MC-80: lượt đi và ăn quân ----
        t.Test("MC-80 lượt đi và ăn quân", () =>
        {
            var g = new Game();
            Eq(Red, g.Turn);
            Eq(NotYourTurn, g.TryMove(Black, new(4, 1), new(5, 1)));
            Eq(IllegalPieceMove, g.TryMove(Red, new(7, 1), new(7, 2)));
            Eq(CaptureOwnPiece, g.TryMove(Red, new(10, 1), new(7, 1)));
            Eq(NotYourPiece, g.TryMove(Red, new(4, 1), new(5, 1)));
            Eq(NoPiece, g.TryMove(Red, new(6, 1), new(5, 1)));
            Eq(OutOfBoard, g.TryMove(Red, new(7, 1), new(0, 1)));
            Eq(Red, g.Turn); // nước sai không đổi lượt

            Eq(Ok, g.TryMove(Red, new(8, 2), new(1, 2))); // Pháo ăn Mã
            Eq(Black, g.Turn);
            Eq(new Piece(Black, Horse), g.Captured.Single());
            Eq(1, g.MoveCount);
        });
    }
}
