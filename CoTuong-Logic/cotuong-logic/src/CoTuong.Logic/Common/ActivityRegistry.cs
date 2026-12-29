namespace CoTuong.Logic.Common;

// Một người chỉ ở một phòng hoặc một ván với máy tại một thời điểm (MC-33, MC-61).
// Dùng chung cho phòng và đấu máy. Chạy nhiều instance thì thay bằng ràng buộc trong database.
public sealed class ActivityRegistry
{
    private readonly object _sync = new();
    private readonly Dictionary<string, string> _current = new();

    public bool TryEnter(string userId, string activity)
    {
        lock (_sync)
        {
            if (_current.TryGetValue(userId, out var now)) return now == activity;
            _current[userId] = activity;
            return true;
        }
    }

    public void Leave(string userId, string activity)
    {
        lock (_sync)
        {
            if (_current.TryGetValue(userId, out var now) && now == activity) _current.Remove(userId);
        }
    }

    public string? Current(string userId)
    {
        lock (_sync) return _current.GetValueOrDefault(userId);
    }
}
