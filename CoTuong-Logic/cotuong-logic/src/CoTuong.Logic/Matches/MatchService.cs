using CoTuong.Logic.Chess;
using CoTuong.Logic.Common;
using CoTuong.Logic.Rooms;

namespace CoTuong.Logic.Matches;

public enum MatchStatus { Playing, Paused, Finished }

public sealed record MatchView(string Id, string RoomCode, string RedId, string BlackId, MatchStatus Status,
    Side Turn, bool InCheck, IReadOnlyList<SquareDto> Board, MoveRecord? LastMove, int MoveCount,
    long? RedMs, long? BlackMs, GameResult? Result, Side? DrawOfferBy, DateTimeOffset? DrawOfferExpiresAt);

internal sealed class Match
{
    public required string Id { get; init; }
    public required string RoomCode { get; init; }
    public required string RedId { get; init; }
    public required string BlackId { get; init; }
    public int? TimeMinutes { get; init; }
    public required PlayedGame Game { get; init; }
    public required GameClock Clock { get; init; }
    public MatchStatus Status { get; set; } = MatchStatus.Playing;
    public GameResult? Result { get; set; }
    public (Side By, DateTimeOffset ExpiresAt)? DrawOffer { get; set; }
    public Dictionary<Side, int> MovesSinceOffer { get; } = new();
    public Side? SaveRequestedBy { get; set; }

    public Side? SideOf(string userId) => userId == RedId ? Side.Red : userId == BlackId ? Side.Black : null;
    public string Player(Side side) => side == Side.Red ? RedId : BlackId;
    public string[] Players => new[] { RedId, BlackId };
}

// MC-81 (kết quả), MC-82 (đầu hàng, đề nghị hòa). Phần lưu/tải ván nằm ở SavedGames.cs.
public sealed partial class MatchService
{
    public static readonly TimeSpan DrawOfferLifetime = TimeSpan.FromSeconds(30);
    public const int MovesBeforeNewOffer = 5;

    private readonly object _sync = new();
    private readonly Dictionary<string, Match> _matches = new();
    private readonly RoomService _rooms;
    private readonly IGameStore _store;
    private readonly INotifier _notifier;
    private readonly TimeProvider _time;

    // Ván kết thúc hoặc tạm dừng: (mã phòng). Dùng để tắt cuộc gọi.
    public event Action<string>? GameStopped;

    public MatchService(RoomService rooms, IGameStore store, INotifier? notifier = null, TimeProvider? time = null)
    {
        _rooms = rooms;
        _store = store;
        _notifier = notifier ?? new NullNotifier();
        _time = time ?? TimeProvider.System;
        rooms.PlayerLeftWhilePlaying += ForfeitByLeaving;
    }

    public Outcome<MatchView> Start(string userId, string roomCode)
    {
        lock (_sync)
        {
            var id = Guid.NewGuid().ToString("N");
            var setup = _rooms.BeginGame(userId, roomCode, id);
            if (setup.Value is not { } s) return new Outcome<MatchView>(null, setup.Error);
            var match = new Match
            {
                Id = id, RoomCode = s.RoomCode, RedId = s.RedId, BlackId = s.BlackId, TimeMinutes = s.TimeMinutes,
                Game = new PlayedGame(), Clock = GameClock.Minutes(s.TimeMinutes)
            };
            match.Clock.Start(Side.Red, _time.GetUtcNow()); // giờ của Đỏ chạy ngay khi bắt đầu
            _matches[id] = match;
            var view = View(match);
            _notifier.Notify(match.Players, "GameStarted", view);
            return Outcome.Success(view);
        }
    }

    public Outcome<MatchView> Get(string userId, string matchId)
    {
        lock (_sync)
        {
            if (!_matches.TryGetValue(matchId, out var match) || match.SideOf(userId) is null) return NotFound();
            ExpireIfOutOfTime(match);
            return Outcome.Success(View(match));
        }
    }

    public Outcome<MatchView> Move(string userId, string matchId, Position from, Position to)
    {
        lock (_sync)
        {
            if (Playing(userId, matchId, out var match, out var side) is { } error) return error;
            var now = _time.GetUtcNow();
            var result = match!.Game.TryMove(side, from, to, now, match.Clock);
            if (result != MoveResult.Ok) return Fail(result.ToString(), MoveMessage(result));

            // Chỉ đếm với bên đã từng đề nghị hòa; lần đề nghị đầu tiên không phải chờ.
            if (match.MovesSinceOffer.ContainsKey(side)) match.MovesSinceOffer[side]++;
            // Đối thủ đi nước tiếp theo coi như từ chối đề nghị hòa.
            if (match.DrawOffer is { } offer && offer.By != side)
            {
                match.DrawOffer = null;
                _notifier.Notify(new[] { match.Player(offer.By) }, "DrawDeclined", new { match.Id });
            }
            _notifier.Notify(match.Players, "MoveMade", View(match));
            if (match.Game.Verdict() is { } verdict) Finish(match, verdict.Winner, verdict.Reason);
            return Outcome.Success(View(match));
        }
    }

    // Được đầu hàng cả khi chưa đến lượt.
    public Outcome<MatchView> Resign(string userId, string matchId)
    {
        lock (_sync)
        {
            if (Playing(userId, matchId, out var match, out var side) is { } error) return error;
            Finish(match!, PlayedGame.Opposite(side), EndReason.Resign);
            return Outcome.Success(View(match!));
        }
    }

    public Outcome<MatchView> OfferDraw(string userId, string matchId)
    {
        lock (_sync)
        {
            if (Playing(userId, matchId, out var match, out var side) is { } error) return error;
            var now = _time.GetUtcNow();
            if (match!.DrawOffer is { } pending && now < pending.ExpiresAt)
                return Fail("DRAW_PENDING", "Đang có một đề nghị hòa chờ trả lời");
            if (match.MovesSinceOffer.TryGetValue(side, out var moves) && moves < MovesBeforeNewOffer)
                return Fail("DRAW_TOO_SOON", $"Đi thêm {MovesBeforeNewOffer - moves} nước nữa mới được đề nghị hòa lại");
            match.DrawOffer = (side, now + DrawOfferLifetime);
            match.MovesSinceOffer[side] = 0;
            _notifier.Notify(new[] { match.Player(PlayedGame.Opposite(side)) }, "DrawOffered",
                new { match.Id, ExpiresAt = now + DrawOfferLifetime });
            return Outcome.Success(View(match));
        }
    }

    public Outcome<MatchView> RespondDraw(string userId, string matchId, bool accept)
    {
        lock (_sync)
        {
            if (Playing(userId, matchId, out var match, out var side) is { } error) return error;
            if (match!.DrawOffer is not { } offer || offer.By == side)
                return Fail("NO_DRAW_OFFER", "Không có đề nghị hòa để trả lời");
            match.DrawOffer = null;
            if (_time.GetUtcNow() >= offer.ExpiresAt) return Fail("DRAW_EXPIRED", "Đề nghị hòa đã hết hạn");
            if (accept) Finish(match, null, EndReason.AgreedDraw);
            else _notifier.Notify(new[] { match.Player(offer.By) }, "DrawDeclined", new { match.Id });
            return Outcome.Success(View(match));
        }
    }

    // Phần theo dõi kết nối (MC-79) gọi vào khi quá 60 giây; loser = null khi cả hai cùng mất kết nối.
    public void EndByDisconnect(string matchId, Side? loser)
    {
        lock (_sync)
        {
            if (!_matches.TryGetValue(matchId, out var match) || match.Status != MatchStatus.Playing) return;
            Finish(match, loser is { } l ? PlayedGame.Opposite(l) : null, EndReason.Disconnect);
        }
    }

    // Gọi định kỳ (ví dụ mỗi giây): xử thua hết giờ và hết hạn đề nghị hòa.
    public void Tick()
    {
        lock (_sync)
        {
            var now = _time.GetUtcNow();
            foreach (var match in _matches.Values.Where(m => m.Status == MatchStatus.Playing).ToList())
            {
                if (ExpireIfOutOfTime(match)) continue;
                if (match.DrawOffer is { } offer && now >= offer.ExpiresAt)
                {
                    match.DrawOffer = null;
                    _notifier.Notify(match.Players, "DrawExpired", new { match.Id });
                }
            }
        }
    }

    private void ForfeitByLeaving(string roomCode, string userId)
    {
        lock (_sync)
        {
            var match = _matches.Values.FirstOrDefault(m => m.RoomCode == roomCode && m.Status == MatchStatus.Playing);
            if (match?.SideOf(userId) is { } side) Finish(match, PlayedGame.Opposite(side), EndReason.Resign);
        }
    }

    private bool ExpireIfOutOfTime(Match match)
    {
        if (match.Status != MatchStatus.Playing || !match.Clock.Expired(_time.GetUtcNow())) return false;
        Finish(match, PlayedGame.Opposite(match.Game.Turn), EndReason.Timeout);
        return true;
    }

    // Chốt chặn duy nhất: sự kiện kết thúc server nhận trước thắng, các sự kiện sau bị bỏ qua.
    private void Finish(Match match, Side? winner, EndReason reason)
    {
        if (match.Status != MatchStatus.Playing) return;
        var now = _time.GetUtcNow();
        match.Clock.Stop(now);
        match.Status = MatchStatus.Finished;
        match.DrawOffer = null;
        match.SaveRequestedBy = null;
        match.Result = new GameResult(winner, reason, now, match.Game.Moves.Count);
        Persist(match);
        _rooms.MarkFinished(match.RoomCode);
        _notifier.Notify(match.Players, "GameEnded", View(match));
        GameStopped?.Invoke(match.RoomCode);
    }

    private void Persist(Match match)
    {
        var now = _time.GetUtcNow();
        _store.Upsert(new StoredGame(match.Id, match.RedId, match.BlackId, match.TimeMinutes, match.Game.Moves.ToList(),
            match.Clock.Remaining(Side.Red, now), match.Clock.Remaining(Side.Black, now), match.Result, now));
    }

    // Kiểm tra chung: đúng người chơi của ván, ván đang chơi, chưa hết giờ.
    private Outcome<MatchView>? Playing(string userId, string matchId, out Match? match, out Side side)
    {
        side = default;
        if (!_matches.TryGetValue(matchId, out match) || match.SideOf(userId) is not { } s) return NotFound();
        side = s;
        if (ExpireIfOutOfTime(match)) return Fail("TIME_EXPIRED", "Đã hết giờ, ván đã kết thúc");
        return match.Status == MatchStatus.Playing ? null : Fail("GAME_NOT_ACTIVE", "Ván không còn đang chơi");
    }

    private MatchView View(Match m)
    {
        var now = _time.GetUtcNow();
        return new MatchView(m.Id, m.RoomCode, m.RedId, m.BlackId, m.Status, m.Game.Turn, m.Game.InCheck,
            m.Game.Squares(), m.Game.Moves.Count > 0 ? m.Game.Moves[^1] : null, m.Game.Moves.Count,
            m.Clock.Remaining(Side.Red, now), m.Clock.Remaining(Side.Black, now), m.Result,
            m.DrawOffer?.By, m.DrawOffer?.ExpiresAt);
    }

    internal static string MoveMessage(MoveResult result) => result switch
    {
        MoveResult.NotYourTurn => "Chưa đến lượt của bạn",
        MoveResult.LeavesGeneralInCheck => "Nước này để Tướng bị chiếu",
        MoveResult.GeneralsFacing => "Hai Tướng không được đối mặt",
        _ => "Nước đi không hợp lệ"
    };

    private static Outcome<MatchView> Fail(string code, string message) => Outcome.Fail<MatchView>(code, message);
    private static Outcome<MatchView> NotFound() => Fail("NOT_FOUND", "Không tìm thấy ván đấu");
}
