using CoTuong.Logic.Chess;

namespace CoTuong.Logic.Matches;

// Đồng hồ tối thiểu theo MC-73 (server giữ giờ). Nếu dự án đã có đồng hồ của MC-77 thì dùng bản đó.
public sealed class GameClock
{
    private long? _red, _black;
    private Side? _running;
    private DateTimeOffset _since;

    public GameClock(long? redMs, long? blackMs)
    {
        _red = redMs;
        _black = blackMs;
    }

    public static GameClock Minutes(int? minutes) => new(minutes * 60_000L, minutes * 60_000L);

    // null = không giới hạn.
    public long? Remaining(Side side, DateTimeOffset now)
    {
        var left = side == Side.Red ? _red : _black;
        if (left is null || _running != side) return left;
        return Math.Max(0, left.Value - (long)(now - _since).TotalMilliseconds);
    }

    public bool Expired(DateTimeOffset now) => _running is { } side && Remaining(side, now) == 0;

    public void Start(Side side, DateTimeOffset now)
    {
        Stop(now);
        _running = side;
        _since = now;
    }

    public void Stop(DateTimeOffset now)
    {
        if (_running == Side.Red) _red = Remaining(Side.Red, now);
        else if (_running == Side.Black) _black = Remaining(Side.Black, now);
        _running = null;
    }
}
