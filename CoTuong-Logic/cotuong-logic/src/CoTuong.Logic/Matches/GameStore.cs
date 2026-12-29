namespace CoTuong.Logic.Matches;

// Một ván đã lưu (tạm dừng) hoặc đã có kết quả. Cài IGameStore bằng database của dự án.
public sealed record StoredGame(string Id, string RedId, string BlackId, int? TimeMinutes,
    IReadOnlyList<MoveRecord> Moves, long? RedMs, long? BlackMs, GameResult? Result, DateTimeOffset UpdatedAt)
{
    // Người đã xóa ván khỏi danh sách của mình (MC-84).
    public IReadOnlySet<string> HiddenFor { get; init; } = new HashSet<string>();

    public bool Paused => Result is null;
    public bool IsPlayer(string userId) => userId == RedId || userId == BlackId;
    public bool VisibleTo(string userId) => IsPlayer(userId) && !HiddenFor.Contains(userId);
}

public interface IGameStore
{
    StoredGame? Get(string id);
    void Upsert(StoredGame game); // cùng Id thì ghi đè, không tạo bản mới
    void Delete(string id);
    IReadOnlyList<StoredGame> ForPlayer(string userId);
}

public sealed class InMemoryGameStore : IGameStore
{
    private readonly object _sync = new();
    private readonly Dictionary<string, StoredGame> _games = new();

    public StoredGame? Get(string id)
    {
        lock (_sync) return _games.GetValueOrDefault(id);
    }

    public void Upsert(StoredGame game)
    {
        lock (_sync) _games[game.Id] = game;
    }

    public void Delete(string id)
    {
        lock (_sync) _games.Remove(id);
    }

    public IReadOnlyList<StoredGame> ForPlayer(string userId)
    {
        lock (_sync) return _games.Values.Where(g => g.IsPlayer(userId)).ToList();
    }
}
