using System.Collections.Concurrent;

namespace CoTuong.Logic.Chat;

// Cửa sổ trượt: tối đa 5 tin trong 5 giây cho mỗi người (MC-129). Khóa theo userId, không theo connectionId.
public sealed class RateLimiter
{
    private readonly ConcurrentDictionary<string, Queue<long>> _sent = new();
    private readonly TimeProvider _time;
    private readonly int _limit;
    private readonly TimeSpan _window;

    public RateLimiter(TimeProvider? time = null, int limit = 5, TimeSpan? window = null)
    {
        _time = time ?? TimeProvider.System;
        _limit = limit;
        _window = window ?? TimeSpan.FromSeconds(5);
    }

    public bool TryAcquire(string userId)
    {
        var queue = _sent.GetOrAdd(userId, _ => new Queue<long>());
        lock (queue)
        {
            var now = _time.GetTimestamp();
            while (queue.Count > 0 && _time.GetElapsedTime(queue.Peek(), now) >= _window) queue.Dequeue();
            if (queue.Count >= _limit) return false; // tin bị từ chối không tính thêm
            queue.Enqueue(now);
            return true;
        }
    }
}
