using System.Diagnostics;
using CoTuong.Logic.Bot;
using CoTuong.Logic.Chess;
using CoTuong.Logic.Matches;
using static CoTuong.Logic.Tests.TestRunner;

namespace CoTuong.Logic.Tests;

public static class BotTests
{
    private static Position P(int row, int col) => new(row, col);

    // Bot chọn nước hợp lệ đầu tiên; có thể "nghĩ" lâu bằng giờ giả.
    private sealed class FirstMove : IBotEngine
    {
        public Action? Think;
        public (Position From, Position To)? ChooseMove(Board board, Side side, BotLevel level, TimeSpan budget)
        {
            Think?.Invoke();
            return MoveRules.LegalMoves(board, side).First();
        }
    }

    private static Logic.Common.Outcome<BotGameView> MoveHorse(BotGameService bot, string id, bool back = false) =>
        bot.Move("an", id, back ? P(8, 3) : P(10, 2), back ? P(10, 2) : P(8, 3));

    public static void Run(TestRunner t)
    {
        t.Test("MC-108: cầm Đen thì máy đi trước; trả bàn cờ, nước máy, chiếu", () =>
        {
            var w = new World();
            var game = w.Bot().Create("an", BotLevel.Easy, Side.Black, 10).Value!;
            Eq(1, game.MoveCount);
            Eq(Side.Red, game.BotMove!.Side);
            Eq(Side.Black, game.Turn);
            Eq(false, game.InCheck);
            True(game.Board.Count is 31 or 32); // mức Dễ có thể ăn quân ngay nước đầu
        });

        t.Test("MC-108: nước người chơi được kiểm tra như ván hai người", () =>
        {
            var w = new World();
            var bot = w.Bot();
            var id = bot.Create("an", BotLevel.Easy, Side.Red, null).Value!.Id;
            Eq("IllegalPieceMove", bot.Move("an", id, P(10, 2), P(9, 2)).Error!.Code);
            Eq("NotYourPiece", bot.Move("an", id, P(1, 2), P(3, 3)).Error!.Code);
            Eq("NOT_FOUND", bot.Move("binh", id, P(10, 2), P(8, 3)).Error!.Code);
            var after = MoveHorse(bot, id).Value!;
            Eq(2, after.MoveCount);
            Eq(Side.Black, after.BotMove!.Side);
        });

        t.Test("MC-108: đang ở phòng thì không tạo được ván; đang chơi với máy thì không tạo phòng", () =>
        {
            var w = new World();
            w.Rooms.Create("an", World.Request());
            Eq("ALREADY_IN_ROOM", w.Bot().Create("an", BotLevel.Easy, Side.Red, 10).Error!.Code);
            w.Bot().Create("binh", BotLevel.Easy, Side.Red, 10);
            Eq("ALREADY_IN_ROOM", w.Rooms.Create("binh", World.Request()).Error!.Code);
        });

        t.Test("MC-108: đồng hồ máy chạy khi nghĩ; máy hết giờ thì người chơi thắng", () =>
        {
            var w = new World();
            var engine = new FirstMove();
            var bot = w.Bot(engine);
            var id = bot.Create("an", BotLevel.Medium, Side.Red, 5).Value!.Id;
            engine.Think = () => w.Time.Advance(100);
            var first = MoveHorse(bot, id).Value!;
            Eq(300_000L, first.RedMs!.Value);
            Eq(200_000L, first.BlackMs!.Value);
            engine.Think = () => w.Time.Advance(201);
            var last = MoveHorse(bot, id, back: true).Value!;
            Eq(EndReason.Timeout, last.Result!.Reason);
            Eq(Side.Red, last.Result.Winner!.Value);
        });

        t.Test("MC-108: người chơi hết giờ thì server xử thua, kết quả ghi là ván với máy", () =>
        {
            var w = new World();
            var bot = w.Bot();
            var id = bot.Create("an", BotLevel.Easy, Side.Red, 5).Value!.Id;
            w.Time.Advance(301);
            bot.Tick();
            var saved = w.BotGames.Get(id)!;
            Eq(BotGameStatus.Finished, saved.Status);
            Eq(Side.Black, saved.Result!.Winner!.Value);
            True(w.Activity.Current("an") is null);
        });

        t.Test("MC-132: tạm dừng thì đồng hồ dừng; chơi tiếp đúng như lúc dừng", () =>
        {
            var w = new World();
            var bot = w.Bot(new FirstMove());
            var id = bot.Create("an", BotLevel.Medium, Side.Red, 10).Value!.Id;
            w.Time.Advance(30);
            MoveHorse(bot, id);
            w.Time.Advance(10);
            var paused = bot.Pause("an", id).Value!;
            Eq(560_000L, paused.RedMs!.Value);
            w.Time.Advance(5000);
            bot.Tick();
            True(w.Rooms.Create("an", World.Request()).Ok, "tạm dừng thì vào phòng được");
            Eq("ALREADY_IN_ROOM", bot.Resume("an", id).Error!.Code);
            w.Rooms.Leave("an", w.Rooms.RoomOf("an")!);
            // Dịch vụ mới trên cùng kho, như server khởi động lại.
            var again = w.Bot(new FirstMove()).Resume("an", id).Value!;
            True(paused.Board.SequenceEqual(again.Board), "bàn cờ");
            Eq(paused.Turn, again.Turn);
            Eq(560_000L, again.RedMs!.Value);
            Eq(paused.BlackMs, again.BlackMs);
            Eq(BotLevel.Medium, again.Level);
            Eq(Side.Red, again.PlayerColor);
        });

        t.Test("MC-132: tối đa 1 ván dở; tạo mới thì phải xác nhận bỏ", () =>
        {
            var w = new World();
            var bot = w.Bot();
            var id = bot.Create("an", BotLevel.Easy, Side.Red, 10).Value!.Id;
            Eq("UNFINISHED_GAME", bot.Create("an", BotLevel.Hard, Side.Red, 10).Error!.Code);
            Eq(id, bot.Unfinished("an")!.Id);
            var next = bot.Create("an", BotLevel.Easy, Side.Red, 10, discardExisting: true).Value!;
            Eq("NOT_FOUND", bot.Get("an", id).Error!.Code);
            Eq(next.Id, bot.Unfinished("an")!.Id);
        });

        t.Test("MC-133: đi lại lùi một cặp nước, Trung bình 3 lần, không cộng giờ", () =>
        {
            var w = new World();
            var bot = w.Bot(new FirstMove());
            var start = bot.Create("an", BotLevel.Medium, Side.Red, 10).Value!;
            Eq("NOTHING_TO_UNDO", bot.Undo("an", start.Id).Error!.Code);
            for (var i = 0; i < 3; i++)
            {
                MoveHorse(bot, start.Id);
                w.Time.Advance(10);
                var undone = bot.Undo("an", start.Id).Value!;
                Eq(0, undone.MoveCount);
                True(undone.Board.SequenceEqual(start.Board));
                Eq(600_000L - 10_000 * (i + 1), undone.RedMs!.Value);
                Eq(2 - i, undone.UndosLeft!.Value);
                Eq(3, undone.HintsLeft!.Value); // đếm riêng
                Eq(true, undone.Assisted);
            }
            MoveHorse(bot, start.Id);
            Eq("NO_UNDO_LEFT", bot.Undo("an", start.Id).Error!.Code);
        });

        t.Test("MC-133: gợi ý trả ô đi, ô đến; hết lượt báo mã lỗi; Dễ không giới hạn, Khó không có", () =>
        {
            var w = new World();
            var bot = w.Bot(new FirstMove());
            var medium = bot.Create("an", BotLevel.Medium, Side.Red, 10).Value!;
            for (var i = 2; i >= 0; i--) Eq(i, bot.GetHint("an", medium.Id).Value!.HintsLeft!.Value);
            Eq("NO_HINT_LEFT", bot.GetHint("an", medium.Id).Error!.Code);
            Eq(3, bot.Get("an", medium.Id).Value!.UndosLeft!.Value);

            var hard = bot.Create("an", BotLevel.Hard, Side.Red, 10, true).Value!;
            Eq("NO_HINT_LEFT", bot.GetHint("an", hard.Id).Error!.Code);
            MoveHorse(bot, hard.Id);
            Eq("NO_UNDO_LEFT", bot.Undo("an", hard.Id).Error!.Code);

            var easy = bot.Create("an", BotLevel.Easy, Side.Red, 10, true).Value!;
            for (var i = 0; i < 6; i++) True(bot.GetHint("an", easy.Id).Value!.HintsLeft is null);
            Eq("NOT_FOUND", bot.Undo("an", "id-van-hai-nguoi").Error!.Code);
        });

        t.Test("MC-134: thống kê theo mức, có hỗ trợ, ván dở không tính", () =>
        {
            var w = new World();
            var bot = w.Bot(new FirstMove());
            var a = bot.Create("an", BotLevel.Easy, Side.Red, 5).Value!.Id;
            bot.Resign("an", a);
            var b = bot.Create("an", BotLevel.Easy, Side.Black, 5).Value!.Id; // máy đi trước
            bot.GetHint("an", b);
            w.Time.Advance(301);
            bot.Tick(); // người chơi hết giờ
            var c = bot.Create("an", BotLevel.Medium, Side.Red, 5).Value!.Id;
            bot.Pause("an", c);
            var stats = bot.Stats("an");
            var easy = stats.Single(s => s.Level == BotLevel.Easy);
            Eq((0, 2, 0, 1), (easy.Wins, easy.Losses, easy.Draws, easy.Assisted));
            Eq(0d, easy.WinRate);
            Eq((0, 0, 0), stats.Where(s => s.Level == BotLevel.Medium).Select(s => (s.Wins, s.Losses, s.Draws)).Single());
            True(bot.Stats("binh").All(s => s.Wins + s.Losses + s.Draws == 0));
        });

        t.Test("Bộ chọn nước: chiếu bí trong một nước thì mức Trung bình phải chọn", () =>
        {
            var board = new Board();
            board[P(1, 5)] = new Piece(Side.Black, PieceType.General);
            board[P(10, 4)] = new Piece(Side.Red, PieceType.General);
            board[P(2, 1)] = new Piece(Side.Red, PieceType.Chariot);
            board[P(5, 9)] = new Piece(Side.Red, PieceType.Chariot);
            var move = new SimpleBotEngine().ChooseMove(board, Side.Red, BotLevel.Medium, TimeSpan.FromSeconds(5))!.Value;
            var game = new Game(board.Clone(), Side.Red);
            Eq(MoveResult.Ok, game.TryMove(Side.Red, move.From, move.To));
            True(!MoveRules.LegalMoves(game.Board, Side.Black).Any(), "phải là chiếu bí");
        });

        t.Test("Bộ chọn nước: mọi mức trả nước hợp lệ trong thời gian cho phép, không sửa bàn cờ", () =>
        {
            var board = Board.Initial();
            var before = board.Pieces().ToList();
            foreach (var level in new[] { BotLevel.Easy, BotLevel.Medium, BotLevel.Hard })
            {
                var clock = Stopwatch.StartNew();
                var move = new SimpleBotEngine().ChooseMove(board, Side.Red, level, TimeSpan.FromSeconds(1))!.Value;
                True(clock.Elapsed < TimeSpan.FromSeconds(3), $"{level} chạy {clock.Elapsed}");
                Eq(MoveResult.Ok, MoveRules.Validate(board, Side.Red, Side.Red, move.From, move.To));
                True(board.Pieces().SequenceEqual(before));
            }
        });
    }
}
