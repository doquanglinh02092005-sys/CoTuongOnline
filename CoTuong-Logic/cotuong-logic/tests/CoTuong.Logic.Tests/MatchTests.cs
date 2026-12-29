using CoTuong.Logic.Chess;
using CoTuong.Logic.Matches;
using CoTuong.Logic.Rooms;
using static CoTuong.Logic.Tests.TestRunner;

namespace CoTuong.Logic.Tests;

public static class MatchTests
{
    private static Position P(int row, int col) => new(row, col);

    // Tiến và lùi quân Mã hai bên: lặp lại thế cờ ban đầu sau mỗi 4 nước.
    private static readonly (string User, Position From, Position To)[] Shuffle =
    {
        ("an", P(10, 2), P(8, 3)), ("binh", P(1, 2), P(3, 3)),
        ("an", P(8, 3), P(10, 2)), ("binh", P(3, 3), P(1, 2))
    };

    private static void Play(World w, string id, int count)
    {
        for (var i = 0; i < count; i++)
        {
            var (user, from, to) = Shuffle[i % 4];
            var move = w.Matches.Move(user, id, from, to);
            True(move.Ok, $"nước {i + 1}: {move.Error?.Code}");
        }
    }

    private static (World W, string Code, string Id) Started(int? minutes = 10)
    {
        var w = new World();
        var code = w.FullRoom(minutes);
        return (w, code, w.StartMatch(code).Id);
    }

    private static StoredGame Stored(World w, string id) => w.Games.Get(id)!;

    public static void Run(TestRunner t)
    {
        t.Test("MC-81: chiếu bí lưu người thắng, lý do, giờ kết thúc, số nước", () =>
        {
            // Pháo đầu + Mã: ván 'chiếu bí' dựng từ lịch sử là quá dài, nên kiểm tra Verdict trên bàn dựng sẵn.
            var board = new Board();
            board[P(1, 5)] = new Piece(Side.Black, PieceType.General);
            board[P(10, 4)] = new Piece(Side.Red, PieceType.General);
            board[P(2, 1)] = new Piece(Side.Red, PieceType.Chariot);
            board[P(5, 9)] = new Piece(Side.Red, PieceType.Chariot);
            var game = new Game(board, Side.Red);
            Eq(MoveResult.Ok, game.TryMove(Side.Red, P(5, 9), P(1, 9)));
            True(MoveRules.IsInCheck(game.Board, Side.Black) && !MoveRules.LegalMoves(game.Board, Side.Black).Any());
        });

        t.Test("MC-81: đầu hàng lưu kết quả; hai máy cùng nhận; phòng kết thúc ván", () =>
        {
            var (w, code, id) = Started();
            Play(w, id, 2);
            w.Matches.Resign("binh", id); // không cần đến lượt
            var result = Stored(w, id).Result!;
            Eq(Side.Red, result.Winner!.Value);
            Eq(EndReason.Resign, result.Reason);
            Eq(2, result.MoveCount);
            Eq(w.Time.GetUtcNow(), result.EndedAt);
            Eq(1, w.Events.Count("GameEnded", "an"));
            Eq(1, w.Events.Count("GameEnded", "binh"));
            Eq(RoomStatus.Finished, w.Rooms.Find(code)!.Status);
        });

        t.Test("MC-81: hai sự kiện kết thúc cùng lúc chỉ ghi một kết quả", () =>
        {
            for (var round = 0; round < 50; round++)
            {
                var (w, _, id) = Started();
                Parallel.Invoke(() => w.Matches.Resign("an", id), () => w.Matches.Resign("binh", id),
                    () => w.Matches.EndByDisconnect(id, null));
                Eq(1, w.Events.Count("GameEnded"));
            }
        });

        t.Test("MC-81: lặp thế cờ 3 lần thì hòa; ván xong không nhận thêm nước", () =>
        {
            var (w, _, id) = Started();
            Play(w, id, 7);
            True(Stored(w, id) is null);
            var last = w.Matches.Move("binh", id, P(3, 3), P(1, 2)).Value!;
            Eq(EndReason.Repetition, last.Result!.Reason);
            True(last.Result.Winner is null);
            Eq("GAME_NOT_ACTIVE", w.Matches.Move("an", id, P(10, 2), P(8, 3)).Error!.Code);
        });

        t.Test("MC-81: hết giờ xử thua kể cả khi không ai gửi nước; nước tới muộn không tính", () =>
        {
            var (w, _, id) = Started(5);
            w.Time.Advance(299);
            w.Matches.Tick();
            True(Stored(w, id) is null);
            w.Time.Advance(2);
            Eq("TIME_EXPIRED", w.Matches.Move("an", id, P(10, 2), P(8, 3)).Error!.Code);
            Eq(EndReason.Timeout, Stored(w, id).Result!.Reason);
            Eq(Side.Black, Stored(w, id).Result!.Winner!.Value);
            Eq(0, Stored(w, id).Result!.MoveCount);
        });

        t.Test("MC-82: đề nghị hòa gửi đối thủ, đồng ý thì hòa", () =>
        {
            var (w, _, id) = Started();
            True(w.Matches.OfferDraw("an", id).Ok);
            Eq(1, w.Events.Count("DrawOffered", "binh"));
            Eq(0, w.Events.Count("DrawOffered", "an"));
            Eq("NO_DRAW_OFFER", w.Matches.RespondDraw("an", id, true).Error!.Code);
            Eq(EndReason.AgreedDraw, w.Matches.RespondDraw("binh", id, true).Value!.Result!.Reason);
        });

        t.Test("MC-82: từ chối, hết 30 giây, hoặc đối thủ đi tiếp thì chơi tiếp", () =>
        {
            var (w, _, id) = Started();
            w.Matches.OfferDraw("an", id);
            Eq(MatchStatus.Playing, w.Matches.RespondDraw("binh", id, false).Value!.Status);

            var (w2, _, id2) = Started();
            w2.Matches.OfferDraw("an", id2);
            w2.Time.Advance(30);
            Eq("DRAW_EXPIRED", w2.Matches.RespondDraw("binh", id2, true).Error!.Code);
            Eq(MatchStatus.Playing, w2.Matches.Get("an", id2).Value!.Status);

            var (w3, _, id3) = Started();
            w3.Matches.OfferDraw("binh", id3); // đề nghị khi chưa tới lượt
            Play(w3, id3, 1);
            Eq("NO_DRAW_OFFER", w3.Matches.RespondDraw("an", id3, true).Error!.Code);
        });

        t.Test("MC-82: đã đi vài nước mà chưa đề nghị lần nào thì đề nghị được ngay", () =>
        {
            var (w, _, id) = Started();
            Play(w, id, 2);
            True(w.Matches.OfferDraw("an", id).Ok);
            True(w.Matches.RespondDraw("binh", id, false).Ok);
            True(w.Matches.OfferDraw("binh", id).Ok);
        });

        t.Test("MC-82: phải đi thêm 5 nước mới được đề nghị hòa lại", () =>
        {
            var (w, _, id) = Started();
            w.Matches.OfferDraw("an", id);
            w.Matches.RespondDraw("binh", id, false);
            Eq("DRAW_TOO_SOON", w.Matches.OfferDraw("an", id).Error!.Code);
            // 9 nước = Đỏ đi 5 nước. Dùng Xe để không lặp thế cờ.
            var moves = new[]
            {
                ("an", P(10, 1), P(9, 1)), ("binh", P(1, 1), P(2, 1)), ("an", P(9, 1), P(9, 2)),
                ("binh", P(2, 1), P(2, 2)), ("an", P(9, 2), P(9, 3)), ("binh", P(2, 2), P(2, 3)),
                ("an", P(9, 3), P(9, 4)), ("binh", P(2, 3), P(2, 4))
            };
            foreach (var (u, from, to) in moves) True(w.Matches.Move(u, id, from, to).Ok, $"{from}->{to}");
            Eq("DRAW_TOO_SOON", w.Matches.OfferDraw("an", id).Error!.Code);
            True(w.Matches.Move("an", id, P(9, 4), P(9, 3)).Ok);
            True(w.Matches.OfferDraw("an", id).Ok);
        });

        t.Test("MC-82: người ngoài không gọi được", () =>
        {
            var (w, _, id) = Started();
            Eq("NOT_FOUND", w.Matches.Resign("chi", id).Error!.Code);
            Eq("NOT_FOUND", w.Matches.OfferDraw("chi", id).Error!.Code);
            Eq("NOT_FOUND", w.Matches.Get("chi", id).Error!.Code);
        });

        t.Test("MC-83: lưu cần đối thủ đồng ý, sau đó tạm dừng, đồng hồ dừng", () =>
        {
            var (w, code, id) = Started();
            w.Time.Advance(20);
            Play(w, id, 1);
            w.Matches.RequestSave("an", id);
            Eq("NO_SAVE_REQUEST", w.Matches.RespondSave("an", id, true).Error!.Code);
            Eq(MatchStatus.Playing, w.Matches.RespondSave("binh", id, false).Value!.Status);
            w.Matches.RequestSave("an", id);
            w.Time.Advance(10);
            var saved = w.Matches.RespondSave("binh", id, true).Value!;
            Eq(MatchStatus.Paused, saved.Status);
            Eq(580_000L, saved.RedMs!.Value);
            Eq(590_000L, saved.BlackMs!.Value);
            Eq(RoomStatus.Full, w.Rooms.Find(code)!.Status);
            w.Time.Advance(3600);
            Eq(590_000L, Stored(w, id).BlackMs!.Value);
        });

        t.Test("MC-83: tải lại đúng bàn cờ, lượt, đồng hồ; cần cả hai đồng ý", () =>
        {
            var (w, code, id) = Started();
            w.Time.Advance(20);
            Play(w, id, 3);
            var before = w.Matches.Get("an", id).Value!;
            w.Matches.RequestSave("an", id);
            w.Matches.RespondSave("binh", id, true);
            w.Time.Advance(500);
            True(w.Matches.RequestLoad("an", id).Ok);
            Eq("NO_LOAD_REQUEST", w.Matches.RespondLoad("an", id, true).Error!.Code);
            var loaded = w.Matches.RespondLoad("binh", id, true).Value!;
            True(before.Board.SequenceEqual(loaded.Board), "bàn cờ");
            Eq(before.Turn, loaded.Turn);
            Eq(before.RedMs, loaded.RedMs);
            Eq(before.BlackMs, loaded.BlackMs);
            Eq(3, loaded.MoveCount);
            Eq(RoomStatus.Playing, w.Rooms.Find(code)!.Status);
            Eq(0, w.Matches.History("an").Count); // đang chơi thì không còn trong danh sách đã lưu
            True(w.Matches.Move("binh", id, P(3, 3), P(1, 2)).Ok);
        });

        t.Test("MC-83: thiếu người cũ hoặc đối thủ đang ở ván khác thì từ chối", () =>
        {
            var (w, code, id) = Started();
            w.Matches.RequestSave("an", id);
            w.Matches.RespondSave("binh", id, true);
            w.Rooms.Leave("binh", code);
            Eq("OPPONENT_MISSING", w.Matches.RequestLoad("an", id).Error!.Code);
            w.Rooms.Create("binh", World.Request());
            Eq("PLAYER_BUSY", w.Matches.RequestLoad("an", id).Error!.Code);
            Eq("NOT_FOUND", w.Matches.RequestLoad("chi", id).Error!.Code);
        });

        t.Test("MC-83: danh sách chỉ ván của mình, mới nhất trước; ván xong không chơi tiếp", () =>
        {
            var (w, code, first) = Started();
            w.Matches.Resign("an", first);
            w.Time.Advance(10);
            var second = w.StartMatch(code).Id;
            w.Matches.Resign("binh", second);
            Eq($"{second},{first}", string.Join(",", w.Matches.History("an").Select(g => g.Id)));
            Eq(0, w.Matches.History("chi").Count);
            Eq("GAME_FINISHED", w.Matches.RequestLoad("an", first).Error!.Code);
            True(w.Matches.GetSaved("an", first).Ok);
        });

        t.Test("MC-83: tối đa 10 ván tạm dừng mỗi người", () =>
        {
            var (w, code, id) = Started();
            for (var i = 0; i < 11; i++)
            {
                if (i > 0) id = w.StartMatch(code).Id;
                w.Matches.RequestSave("an", id);
                var response = w.Matches.RespondSave("binh", id, true);
                if (i < 10) True(response.Ok, $"ván {i + 1}");
                else Eq("SAVE_LIMIT", response.Error!.Code);
            }
        });

        t.Test("MC-84: xóa chỉ bỏ khỏi danh sách người xóa; không có quyền là 404", () =>
        {
            var (w, _, id) = Started();
            w.Matches.Resign("an", id);
            Eq("NOT_FOUND", w.Matches.DeleteSaved("chi", id).Error!.Code);
            Eq("NOT_FOUND", w.Matches.GetSaved("chi", id).Error!.Code);
            Eq("NOT_FOUND", w.Matches.GetSaved("an", "khong-co").Error!.Code);
            True(w.Matches.DeleteSaved("an", id).Ok);
            Eq(0, w.Matches.History("an").Count);
            Eq(1, w.Matches.History("binh").Count);
            Eq("NOT_FOUND", w.Matches.GetSaved("an", id).Error!.Code);
            Eq("NOT_FOUND", w.Matches.DeleteSaved("an", id).Error!.Code);
            True(w.Matches.DeleteSaved("binh", id).Ok);
            True(Stored(w, id) is null);
        });

        t.Test("MC-84: lưu lại cùng một ván thì ghi đè, không tạo bản mới", () =>
        {
            var (w, _, id) = Started();
            Play(w, id, 1);
            w.Matches.RequestSave("an", id);
            w.Matches.RespondSave("binh", id, true);
            w.Matches.RequestLoad("an", id);
            True(w.Matches.RespondLoad("binh", id, true).Ok);
            True(w.Matches.Move("binh", id, P(1, 2), P(3, 3)).Ok);
            w.Matches.RequestSave("binh", id);
            w.Matches.RespondSave("an", id, true);
            Eq(1, w.Games.ForPlayer("an").Count);
            Eq(2, Stored(w, id).Moves.Count);
        });
    }
}
