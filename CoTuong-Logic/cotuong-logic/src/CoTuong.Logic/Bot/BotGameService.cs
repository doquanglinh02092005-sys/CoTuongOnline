using System.Collections.Concurrent;
using CoTuong.Logic.Chess;
using CoTuong.Logic.Common;
using CoTuong.Logic.Matches;

namespace CoTuong.Logic.Bot;

public enum BotGameStatus { Active, Paused, Finished, Abandoned }

// Bản lưu đủ để chơi tiếp đúng như lúc tạm dừng (MC-132): bàn cờ dựng lại từ Moves.
// RedMs/BlackMs là thời gian còn lại tại thời điểm TurnStartedAt.
public sealed record BotGameRecord(string Id, string UserId, BotLevel Level, Side PlayerColor, int? TimeMinutes,
    IReadOnlyList<MoveRecord> Moves, long? RedMs, long? BlackMs, DateTimeOffset TurnStartedAt,
    BotGameStatus Status, GameResult? Result, int UndosUsed, int HintsUsed, DateTimeOffset UpdatedAt)
{
    public bool Assisted => UndosUsed > 0 || HintsUsed > 0; // "có hỗ trợ"
    public bool Unfinished => Status is BotGameStatus.Active or BotGameStatus.Paused;
}

public interface IBotGameStore
{
    BotGameRecord? Get(string id);
    void Upsert(BotGameRecord game);
    IReadOnlyList<BotGameRecord> ForPlayer(string userId);
    IReadOnlyList<BotGameRecord> Active();
}

public sealed class InMemoryBotGameStore : IBotGameStore
{
    private readonly ConcurrentDictionary<string, BotGameRecord> _games = new();

    public BotGameRecord? Get(string id) => _games.GetValueOrDefault(id);
    public void Upsert(BotGameRecord game) => _games[game.Id] = game;
    public IReadOnlyList<BotGameRecord> ForPlayer(string userId) => _games.Values.Where(g => g.UserId == userId).ToList();
    public IReadOnlyList<BotGameRecord> Active() => _games.Values.Where(g => g.Status == BotGameStatus.Active).ToList();
}

// UndosLeft/HintsLeft = null nghĩa là không giới hạn.
public sealed record BotGameView(string Id, BotLevel Level, Side PlayerColor, BotGameStatus Status, Side Turn,
    bool InCheck, IReadOnlyList<SquareDto> Board, int MoveCount, MoveRecord? BotMove, long? RedMs, long? BlackMs,
    GameResult? Result, bool Assisted, int? UndosLeft, int? HintsLeft);

public sealed record Hint(Position From, Position To, int? HintsLeft);

public sealed record LevelStats(BotLevel Level, int Wins, int Losses, int Draws, double WinRate, int Assisted);

// MC-108 (tạo và chơi), MC-132 (lưu, tạm dừng), MC-133 (đi lại, gợi ý), MC-134 (thống kê).
public sealed class BotGameService
{
    private static readonly int[] AllowedMinutes = { 5, 10, 15, 30 };
    private static readonly TimeSpan MaxThink = TimeSpan.FromSeconds(5);

    private readonly IBotGameStore _store;
    private readonly IBotEngine _engine;
    private readonly ActivityRegistry _activity;
    private readonly TimeProvider _time;
    // Mỗi người chơi một khóa, để hai yêu cầu cùng lúc không ghi đè nhau.
    private readonly ConcurrentDictionary<string, object> _gates = new();

    public BotGameService(IBotGameStore store, IBotEngine engine, ActivityRegistry activity, TimeProvider? time = null)
    {
        _store = store;
        _engine = engine;
        _activity = activity;
        _time = time ?? TimeProvider.System;
    }

    // Số lần đi lại / gợi ý mỗi ván theo MC-117 (đếm riêng).
    public static int? Allowance(BotLevel level) => level switch { BotLevel.Easy => null, BotLevel.Medium => 3, _ => 0 };

    private static string Key(string id) => "bot:" + id;
    private object Gate(string userId) => _gates.GetOrAdd(userId, _ => new object());

    public Outcome<BotGameView> Create(string userId, BotLevel level, Side playerColor, int? timeMinutes,
        bool discardExisting = false)
    {
        if (!Enum.IsDefined(level)) return Fail("LEVEL_INVALID", "Mức độ không hợp lệ");
        if (!Enum.IsDefined(playerColor)) return Fail("COLOR_INVALID", "Màu quân không hợp lệ");
        if (timeMinutes is { } minutes && !AllowedMinutes.Contains(minutes))
            return Fail("TIME_INVALID", "Thời gian chỉ nhận 5, 10, 15, 30 phút hoặc không giới hạn");

        lock (Gate(userId))
        {
            var current = _activity.Current(userId);
            if (current?.StartsWith("room:", StringComparison.Ordinal) == true)
                return Fail("ALREADY_IN_ROOM", "Bạn đang ở trong một phòng");
            var unfinished = _store.ForPlayer(userId).Where(g => g.Unfinished).ToList();
            if (unfinished.Count > 0 && !discardExisting)
                return Fail("UNFINISHED_GAME", "Bạn còn một ván dở với máy. Bỏ ván đó để tạo ván mới?");

            var id = Guid.NewGuid().ToString("N");
            foreach (var old in unfinished)
            {
                _store.Upsert(old with { Status = BotGameStatus.Abandoned });
                _activity.Leave(userId, Key(old.Id));
            }
            if (!_activity.TryEnter(userId, Key(id))) return Fail("ALREADY_IN_ROOM", "Bạn đang ở phòng hoặc ván khác");

            var now = _time.GetUtcNow();
            var clock = GameClock.Minutes(timeMinutes);
            var record = new BotGameRecord(id, userId, level, playerColor, timeMinutes, Array.Empty<MoveRecord>(),
                clock.Remaining(Side.Red, now), clock.Remaining(Side.Black, now), now,
                BotGameStatus.Active, null, 0, 0, now);
            var game = new PlayedGame();
            clock.Start(Side.Red, now);

            MoveRecord? botMove = null;
            if (playerColor == Side.Black) botMove = BotTurn(ref record, game, clock); // máy đi trước
            else record = Save(record, game, clock);
            return Outcome.Success(View(record, game, botMove));
        }
    }

    public Outcome<BotGameView> Get(string userId, string gameId)
    {
        lock (Gate(userId))
        {
            if (Load(userId, gameId) is not { } loaded) return NotFound();
            var (record, game, clock) = loaded;
            ExpireIfOutOfTime(ref record, game, clock);
            return Outcome.Success(View(record, game, null));
        }
    }

    public BotGameRecord? Unfinished(string userId) => _store.ForPlayer(userId).FirstOrDefault(g => g.Unfinished);

    public Outcome<BotGameView> Move(string userId, string gameId, Position from, Position to)
    {
        lock (Gate(userId))
        {
            if (Active(userId, gameId, out var record, out var game, out var clock) is { } error) return error;
            var result = game!.TryMove(record!.PlayerColor, from, to, _time.GetUtcNow(), clock);
            if (result != MoveResult.Ok) return Fail(result.ToString(), MatchService.MoveMessage(result));

            MoveRecord? botMove = null;
            if (game.Verdict() is { } verdict) record = Finish(record, game, clock!, verdict.Winner, verdict.Reason);
            else botMove = BotTurn(ref record, game, clock!);
            return Outcome.Success(View(record, game, botMove));
        }
    }

    public Outcome<BotGameView> Pause(string userId, string gameId)
    {
        lock (Gate(userId))
        {
            if (Active(userId, gameId, out var record, out var game, out var clock) is { } error) return error;
            clock!.Stop(_time.GetUtcNow()); // tạm dừng thì đồng hồ dừng
            record = Save(record! with { Status = BotGameStatus.Paused }, game!, clock);
            _activity.Leave(userId, Key(record.Id));
            return Outcome.Success(View(record, game!, null));
        }
    }

    public Outcome<BotGameView> Resume(string userId, string gameId)
    {
        lock (Gate(userId))
        {
            if (Load(userId, gameId) is not { } loaded) return NotFound();
            var (record, game, clock) = loaded;
            if (record.Status != BotGameStatus.Paused) return Fail("GAME_NOT_PAUSED", "Ván không ở trạng thái tạm dừng");
            if (!_activity.TryEnter(userId, Key(record.Id))) return Fail("ALREADY_IN_ROOM", "Bạn đang ở phòng hoặc ván khác");
            var now = _time.GetUtcNow();
            clock.Start(game.Turn, now);
            record = Save(record with { Status = BotGameStatus.Active }, game, clock);
            return Outcome.Success(View(record, game, null));
        }
    }

    public Outcome<BotGameView> Resign(string userId, string gameId)
    {
        lock (Gate(userId))
        {
            if (Load(userId, gameId) is not { } loaded || !loaded.Record.Unfinished) return NotFound();
            var (record, game, clock) = loaded;
            record = Finish(record, game, clock, PlayedGame.Opposite(record.PlayerColor), EndReason.Resign);
            return Outcome.Success(View(record, game, null));
        }
    }

    // Lùi một cặp nước (của người chơi và của máy). Đồng hồ không được cộng lại.
    public Outcome<BotGameView> Undo(string userId, string gameId)
    {
        lock (Gate(userId))
        {
            if (Active(userId, gameId, out var record, out var game, out var clock) is { } error) return error;
            if (Allowance(record!.Level) is { } limit && record.UndosUsed >= limit)
                return Fail("NO_UNDO_LEFT", "Đã hết lượt đi lại");
            var moves = record.Moves;
            if (moves.Count < 2 || moves[^2].Side != record.PlayerColor)
                return Fail("NOTHING_TO_UNDO", "Chưa có nước nào để đi lại");

            var now = _time.GetUtcNow();
            var rewound = PlayedGame.Replay(moves.Take(moves.Count - 2));
            record = record with { UndosUsed = record.UndosUsed + 1 };
            record = Save(record, rewound, clock!);
            return Outcome.Success(View(record, rewound, null));
        }
    }

    public Outcome<Hint> GetHint(string userId, string gameId)
    {
        lock (Gate(userId))
        {
            if (Active(userId, gameId, out var record, out var game, out var clock) is { } error)
                return new Outcome<Hint>(null, error.Error);
            var limit = Allowance(record!.Level);
            if (limit is { } max && record.HintsUsed >= max) return Outcome.Fail<Hint>("NO_HINT_LEFT", "Đã hết lượt gợi ý");
            if (_engine.ChooseMove(game!.Game.Board, record.PlayerColor, BotLevel.Hard, TimeSpan.FromSeconds(2)) is not { } move) // gợi ý dùng mức mạnh nhất
                return Outcome.Fail<Hint>("NO_MOVE", "Không còn nước đi");
            record = Save(record with { HintsUsed = record.HintsUsed + 1 }, game, clock!);
            return Outcome.Success(new Hint(move.From, move.To, limit - record.HintsUsed));
        }
    }

    // Gọi định kỳ: hết giờ thì server xử thua, kể cả khi không ai gửi nước đi.
    public void Tick()
    {
        foreach (var active in _store.Active())
        {
            lock (Gate(active.UserId))
            {
                if (Load(active.UserId, active.Id) is not { } loaded) continue;
                var (record, game, clock) = loaded;
                ExpireIfOutOfTime(ref record, game, clock);
            }
        }
    }

    // Chỉ thống kê của chính mình; ván chưa xong hoặc đã bỏ thì không tính.
    public IReadOnlyList<LevelStats> Stats(string userId)
    {
        var finished = _store.ForPlayer(userId).Where(g => g.Status == BotGameStatus.Finished).ToList();
        return Enum.GetValues<BotLevel>().Select(level =>
        {
            var games = finished.Where(g => g.Level == level).ToList();
            var wins = games.Count(g => g.Result!.Winner == g.PlayerColor);
            var draws = games.Count(g => g.Result!.Winner is null);
            var rate = games.Count == 0 ? 0 : Math.Round((double)wins / games.Count, 3);
            return new LevelStats(level, wins, games.Count - wins - draws, draws, rate, games.Count(g => g.Assisted));
        }).ToList();
    }

    // Máy nghĩ trong khi đồng hồ của nó chạy.
    private MoveRecord? BotTurn(ref BotGameRecord record, PlayedGame game, GameClock clock)
    {
        var side = game.Turn;
        var budget = MaxThink;
        if (clock.Remaining(side, _time.GetUtcNow()) is { } left && left < 50_000)
            budget = TimeSpan.FromMilliseconds(Math.Min(MaxThink.TotalMilliseconds, Math.Max(20, left / 10)));
        var move = _engine.ChooseMove(game.Game.Board, side, record.Level, budget);
        var now = _time.GetUtcNow();
        if (clock.Expired(now))
        {
            record = Finish(record, game, clock, record.PlayerColor, EndReason.Timeout);
            return null;
        }
        if (move is not { } m || game.TryMove(side, m.From, m.To, now, clock) != MoveResult.Ok)
            throw new InvalidOperationException("Bộ chọn nước trả về nước không hợp lệ");

        if (game.Verdict() is { } verdict) record = Finish(record, game, clock, verdict.Winner, verdict.Reason);
        else record = Save(record, game, clock);
        return game.Moves[^1];
    }

    private bool ExpireIfOutOfTime(ref BotGameRecord record, PlayedGame game, GameClock clock)
    {
        if (record.Status != BotGameStatus.Active || !clock.Expired(_time.GetUtcNow())) return false;
        record = Finish(record, game, clock, PlayedGame.Opposite(game.Turn), EndReason.Timeout);
        return true;
    }

    private BotGameRecord Finish(BotGameRecord record, PlayedGame game, GameClock clock, Side? winner, EndReason reason)
    {
        var now = _time.GetUtcNow();
        clock.Stop(now);
        record = Save(record with { Status = BotGameStatus.Finished, Result = new GameResult(winner, reason, now, game.Moves.Count) },
            game, clock);
        _activity.Leave(record.UserId, Key(record.Id));
        return record;
    }

    private BotGameRecord Save(BotGameRecord record, PlayedGame game, GameClock clock)
    {
        var now = _time.GetUtcNow();
        record = record with
        {
            Moves = game.Moves.ToList(), RedMs = clock.Remaining(Side.Red, now), BlackMs = clock.Remaining(Side.Black, now),
            TurnStartedAt = now, UpdatedAt = now
        };
        _store.Upsert(record);
        return record;
    }

    private (BotGameRecord Record, PlayedGame Game, GameClock Clock)? Load(string userId, string gameId)
    {
        // Không tồn tại, không phải của mình, hoặc đã bỏ: như nhau.
        if (_store.Get(gameId) is not { } record || record.UserId != userId || record.Status == BotGameStatus.Abandoned)
            return null;
        var game = PlayedGame.Replay(record.Moves);
        var clock = new GameClock(record.RedMs, record.BlackMs);
        if (record.Status == BotGameStatus.Active) clock.Start(game.Turn, record.TurnStartedAt);
        return (record, game, clock);
    }

    private Outcome<BotGameView>? Active(string userId, string gameId, out BotGameRecord? record,
        out PlayedGame? game, out GameClock? clock)
    {
        (record, game, clock) = (null, null, null);
        if (Load(userId, gameId) is not { } loaded) return NotFound();
        var (r, g, c) = loaded;
        var expired = ExpireIfOutOfTime(ref r, g, c);
        (record, game, clock) = (r, g, c);
        if (expired) return Fail("TIME_EXPIRED", "Đã hết giờ, ván đã kết thúc");
        return r.Status == BotGameStatus.Active ? null : Fail("GAME_NOT_ACTIVE", "Ván không còn đang chơi");
    }

    private BotGameView View(BotGameRecord record, PlayedGame game, MoveRecord? botMove)
    {
        var clock = new GameClock(record.RedMs, record.BlackMs);
        if (record.Status == BotGameStatus.Active) clock.Start(game.Turn, record.TurnStartedAt);
        var now = _time.GetUtcNow();
        var limit = Allowance(record.Level);
        return new BotGameView(record.Id, record.Level, record.PlayerColor, record.Status, game.Turn, game.InCheck,
            game.Squares(), game.Moves.Count, botMove, clock.Remaining(Side.Red, now), clock.Remaining(Side.Black, now),
            record.Result, record.Assisted, limit - record.UndosUsed, limit - record.HintsUsed);
    }

    private static Outcome<BotGameView> Fail(string code, string message) => Outcome.Fail<BotGameView>(code, message);
    private static Outcome<BotGameView> NotFound() => Fail("NOT_FOUND", "Không tìm thấy ván với máy");
}
