using CoTuong.Logic.Chess;
using CoTuong.Logic.Common;

namespace CoTuong.Logic.Matches;

public sealed record SavedGameSummary(string Id, string RedId, string BlackId, int MoveCount, bool Paused,
    GameResult? Result, DateTimeOffset UpdatedAt);

// MC-83 (lưu, tải lại, lịch sử), MC-84 (xóa, ghi đè, quyền truy cập). Lưu và tải đều cần hai bên đồng ý (MC-74).
public sealed partial class MatchService
{
    public const int MaxPausedGames = 10;
    private readonly Dictionary<string, string> _loadRequests = new(); // gameId -> người xin tải

    public Outcome<MatchView> RequestSave(string userId, string matchId)
    {
        lock (_sync)
        {
            if (Playing(userId, matchId, out var match, out var side) is { } error) return error;
            match!.SaveRequestedBy = side;
            _notifier.Notify(new[] { match.Player(PlayedGame.Opposite(side)) }, "SaveRequested", new { match.Id });
            return Outcome.Success(View(match));
        }
    }

    public Outcome<MatchView> RespondSave(string userId, string matchId, bool accept)
    {
        lock (_sync)
        {
            if (Playing(userId, matchId, out var match, out var side) is { } error) return error;
            if (match!.SaveRequestedBy is not { } by || by == side)
                return Fail("NO_SAVE_REQUEST", "Không có yêu cầu lưu ván");
            match.SaveRequestedBy = null;
            if (!accept)
            {
                _notifier.Notify(new[] { match.Player(by) }, "SaveRejected", new { match.Id });
                return Outcome.Success(View(match));
            }
            if (match.Players.Any(p => _store.ForPlayer(p)
                    .Count(g => g.Paused && g.Id != match.Id && g.VisibleTo(p)) >= MaxPausedGames))
                return Fail("SAVE_LIMIT", "Một người chơi đã có đủ 10 ván tạm dừng");

            match.Clock.Stop(_time.GetUtcNow());
            match.Status = MatchStatus.Paused;
            match.DrawOffer = null;
            Persist(match); // cùng Id nên lưu lại là ghi đè
            _rooms.MarkPaused(match.RoomCode);
            var view = View(match);
            _matches.Remove(match.Id);
            _notifier.Notify(match.Players, "GameSaved", view);
            GameStopped?.Invoke(match.RoomCode);
            return Outcome.Success(view);
        }
    }

    public Outcome<bool> RequestLoad(string userId, string gameId)
    {
        lock (_sync)
        {
            if (CheckLoad(userId, gameId, out var game, out _) is { } error) return error;
            _loadRequests[gameId] = userId;
            var other = userId == game!.RedId ? game.BlackId : game.RedId;
            _notifier.Notify(new[] { other }, "LoadRequested", new { game.Id });
            return Outcome.Success(true);
        }
    }

    public Outcome<MatchView> RespondLoad(string userId, string gameId, bool accept)
    {
        lock (_sync)
        {
            // Kiểm tra người gọi trước để người ngoài không dò được trạng thái ván.
            if (_store.Get(gameId) is not { } stored || !stored.IsPlayer(userId)) return NotFound();
            if (!_loadRequests.TryGetValue(gameId, out var requester) || requester == userId)
                return Fail("NO_LOAD_REQUEST", "Không có yêu cầu tải ván");
            _loadRequests.Remove(gameId);
            if (!accept)
            {
                _notifier.Notify(new[] { requester }, "LoadRejected", new { Id = gameId });
                return Fail("LOAD_REJECTED", "Đã từ chối tải ván");
            }
            if (CheckLoad(requester, gameId, out var game, out var roomCode) is { } error)
                return new Outcome<MatchView>(null, error.Error);

            var match = new Match
            {
                Id = game!.Id, RoomCode = roomCode!, RedId = game.RedId, BlackId = game.BlackId,
                TimeMinutes = game.TimeMinutes, Game = PlayedGame.Replay(game.Moves),
                Clock = new GameClock(game.RedMs, game.BlackMs)
            };
            match.Clock.Start(match.Game.Turn, _time.GetUtcNow());
            _matches[match.Id] = match;
            _rooms.MarkPlaying(roomCode!, match.Id);
            var view = View(match);
            _notifier.Notify(match.Players, "GameLoaded", view);
            return Outcome.Success(view);
        }
    }

    private Outcome<bool>? CheckLoad(string userId, string gameId, out StoredGame? game, out string? roomCode)
    {
        roomCode = null;
        game = _store.Get(gameId);
        if (game is null || !game.VisibleTo(userId))
            return Outcome.Fail<bool>("NOT_FOUND", "Không tìm thấy ván đã lưu");
        if (!game.Paused) return Outcome.Fail<bool>("GAME_FINISHED", "Ván đã có kết quả, chỉ xem lại được");
        roomCode = _rooms.RoomOf(userId);
        if (roomCode is null) return Outcome.Fail<bool>("NOT_IN_ROOM", "Hãy vào phòng cùng đối thủ cũ trước khi tải ván");
        var other = userId == game.RedId ? game.BlackId : game.RedId;
        var otherRoom = _rooms.RoomOf(other);
        if (otherRoom != roomCode)
            return otherRoom is null
                ? Outcome.Fail<bool>("OPPONENT_MISSING", "Thiếu người chơi cũ của ván")
                : Outcome.Fail<bool>("PLAYER_BUSY", "Đối thủ đang ở ván khác");
        if (_rooms.Find(roomCode)?.Status == Rooms.RoomStatus.Playing)
            return Outcome.Fail<bool>("PLAYER_BUSY", "Phòng đang có ván khác");
        return null;
    }

    // Ván tạm dừng đã được tải lại và đang chơi thì không còn nằm trong danh sách đã lưu.
    private bool InProgress(StoredGame game) => game.Paused && _matches.ContainsKey(game.Id);

    // Chỉ ván của người gọi, mới nhất trước.
    public IReadOnlyList<SavedGameSummary> History(string userId)
    {
        lock (_sync)
        {
            return _store.ForPlayer(userId)
                .Where(g => g.VisibleTo(userId) && !InProgress(g))
                .OrderByDescending(g => g.UpdatedAt)
                .Select(g => new SavedGameSummary(g.Id, g.RedId, g.BlackId, g.Moves.Count, g.Paused, g.Result, g.UpdatedAt))
                .ToList();
        }
    }

    // Xem lại: trả bản lưu kèm lịch sử nước đi. Không tồn tại hoặc không có quyền đều là 404.
    public Outcome<StoredGame> GetSaved(string userId, string gameId)
    {
        lock (_sync)
        {
            return _store.Get(gameId) is { } game && game.VisibleTo(userId) && !InProgress(game)
                ? Outcome.Success(game with { HiddenFor = new HashSet<string>() })
                : Outcome.Fail<StoredGame>("NOT_FOUND", "Không tìm thấy ván đã lưu");
        }
    }

    // Chỉ bỏ ván khỏi danh sách của người xóa; đối thủ vẫn thấy.
    public Outcome<bool> DeleteSaved(string userId, string gameId)
    {
        lock (_sync)
        {
            if (_store.Get(gameId) is not { } game || !game.VisibleTo(userId) || InProgress(game))
                return Outcome.Fail<bool>("NOT_FOUND", "Không tìm thấy ván đã lưu");
            var hidden = new HashSet<string>(game.HiddenFor) { userId };
            if (hidden.Contains(game.RedId) && hidden.Contains(game.BlackId)) _store.Delete(gameId);
            else _store.Upsert(game with { HiddenFor = hidden });
            return Outcome.Success(true);
        }
    }
}
