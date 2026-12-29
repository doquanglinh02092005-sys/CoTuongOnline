using System.Security.Cryptography;
using CoTuong.Logic.Chat;
using CoTuong.Logic.Chess;
using CoTuong.Logic.Common;

namespace CoTuong.Logic.Rooms;

// MC-34 (tạo phòng), MC-35 (danh sách, lọc, tham gia), MC-36 (rời phòng, chuyển chủ, đóng phòng).
// Giữ trạng thái trong bộ nhớ, đủ cho 1 instance server. userId luôn lấy từ phiên đăng nhập.
public sealed class RoomService : IRoomChatPolicy
{
    public static readonly TimeSpan IdleLimit = TimeSpan.FromMinutes(30);
    private static readonly int[] AllowedMinutes = { 5, 10, 15, 30 };

    private readonly object _sync = new();
    // Giữ cả phòng đã đóng để mã phòng không bao giờ bị cấp lại (tránh lộ lịch sử chat cũ).
    private readonly Dictionary<string, Room> _rooms = new(StringComparer.OrdinalIgnoreCase);
    private readonly ActivityRegistry _activity;
    private readonly Func<string, string> _hash;
    private readonly Func<string, string, bool> _verify;
    private readonly INotifier _notifier;
    private readonly TimeProvider _time;
    private readonly Func<string> _newCode;

    // Gọi NGOÀI khóa phòng: (mã phòng, người rời khi ván đang chơi).
    public event Action<string, string>? PlayerLeftWhilePlaying;
    // Gọi NGOÀI khóa phòng khi có người rời hoặc phòng đóng (để tắt cuộc gọi).
    public event Action<string>? MembershipReduced;

    public RoomService(ActivityRegistry activity, Func<string, string> hashPassword,
        Func<string, string, bool> verifyPassword, INotifier? notifier = null,
        TimeProvider? time = null, Func<string>? codeGenerator = null)
    {
        _activity = activity;
        _hash = hashPassword;
        _verify = verifyPassword;
        _notifier = notifier ?? new NullNotifier();
        _time = time ?? TimeProvider.System;
        _newCode = codeGenerator ?? (() => RandomNumberGenerator.GetString("ABCDEFGHJKLMNPQRSTUVWXYZ23456789", 6));
    }

    private static string Key(string code) => "room:" + code.ToUpperInvariant();

    public Outcome<RoomView> Create(string userId, CreateRoomRequest request)
    {
        var name = request.Name?.Trim() ?? "";
        var length = name.EnumerateRunes().Count();
        if (length is < 5 or > 50) return Fail("NAME_LENGTH", "Tên phòng từ 5 đến 50 ký tự", "name");
        if (!Enum.IsDefined(request.Type)) return Fail("TYPE_INVALID", "Loại phòng không hợp lệ", "type");
        if (!Enum.IsDefined(request.OwnerColor)) return Fail("COLOR_INVALID", "Màu quân không hợp lệ", "ownerColor");
        if (request.TimeMinutes is { } minutes && !AllowedMinutes.Contains(minutes))
            return Fail("TIME_INVALID", "Thời gian chỉ nhận 5, 10, 15, 30 phút hoặc không giới hạn", "timeMinutes");
        string? hash = null;
        if (request.Type == RoomType.Private)
        {
            if (request.Password is not { Length: >= 4 and <= 16 })
                return Fail("PASSWORD_LENGTH", "Phòng riêng tư cần mật khẩu 4–16 ký tự", "password");
            hash = _hash(request.Password);
        }

        lock (_sync)
        {
            if (_activity.Current(userId) is not null) return Busy();
            var code = _newCode();
            while (_rooms.ContainsKey(code)) code = _newCode(); // trùng mã thì sinh mã khác
            if (!_activity.TryEnter(userId, Key(code))) return Busy();

            var now = _time.GetUtcNow();
            var room = new Room
            {
                Code = code, Name = name, Type = request.Type, PasswordHash = hash, TimeMinutes = request.TimeMinutes,
                OwnerColor = request.OwnerColor, AllowTextChat = request.AllowTextChat,
                AllowVideoChat = request.AllowVideoChat, OwnerId = userId, CreatedAt = now, LastActivity = now
            };
            room.Members.Add(new RoomMember(userId, false));
            _rooms[code] = room;
            return Outcome.Success(room.View());
        }
    }

    // timeMinutes = 0 nghĩa là lọc phòng không giới hạn thời gian.
    public IReadOnlyList<RoomView> List(string? search = null, RoomStatus? status = null, int? timeMinutes = null)
    {
        var term = search?.Trim();
        lock (_sync)
        {
            return _rooms.Values
                .Where(r => r.Type == RoomType.Public && r.Status != RoomStatus.Closed)
                .Where(r => string.IsNullOrEmpty(term)
                    || r.Name.Contains(term, StringComparison.CurrentCultureIgnoreCase)
                    || r.Code.Contains(term, StringComparison.OrdinalIgnoreCase))
                .Where(r => status is null || r.Status == status)
                .Where(r => timeMinutes is null || (timeMinutes == 0 ? r.TimeMinutes is null : r.TimeMinutes == timeMinutes))
                .OrderByDescending(r => r.CreatedAt)
                .Select(r => r.View())
                .ToList();
        }
    }

    public Outcome<RoomView> Join(string userId, string? code, string? password)
    {
        string? hash;
        lock (_sync)
        {
            if (code is null || !_rooms.TryGetValue(code.Trim(), out var found)) return NotFound();
            if (found.Has(userId)) return Outcome.Success(found.View());
            if (found.Status == RoomStatus.Closed) return Closed();
            hash = found.PasswordHash;
        }
        // Kiểm tra mật khẩu ngoài khóa vì hàm băm chạy chậm.
        if (hash is not null && (string.IsNullOrEmpty(password) || password.Length > 16 || !_verify(hash, password)))
            return Fail("WRONG_PASSWORD", "Sai mật khẩu phòng", "password");

        lock (_sync) // hai người cùng vào chỗ cuối: chỉ một người qua được
        {
            var room = _rooms[code.Trim()];
            if (room.Has(userId)) return Outcome.Success(room.View());
            if (room.Status == RoomStatus.Closed) return Closed();
            if (room.Status == RoomStatus.Playing) return Fail("ROOM_PLAYING", "Phòng đang thi đấu");
            if (room.Members.Count >= 2) return Fail("ROOM_FULL", "Phòng đã đầy");
            if (!_activity.TryEnter(userId, Key(room.Code))) return Busy();

            room.Members.Add(new RoomMember(userId, false));
            room.Status = RoomStatus.Full;
            room.LastActivity = _time.GetUtcNow();
            _notifier.Notify(room.MemberIds(), "RoomMemberJoined", new { room.Code, UserId = userId, Room = room.View() });
            return Outcome.Success(room.View());
        }
    }

    public Outcome<bool> Leave(string userId, string code)
    {
        for (var attempt = 0; ; attempt++)
        {
            lock (_sync)
            {
                if (!_rooms.TryGetValue(code, out var room) || !room.Has(userId))
                    return Outcome.Fail<bool>("NOT_IN_ROOM", "Bạn không ở trong phòng này");
                if (room.Status != RoomStatus.Playing || attempt > 0)
                {
                    Remove(room, userId);
                    break;
                }
            }
            // Đang thi đấu: xử như đầu hàng trước (ngoài khóa phòng), rồi mới rời.
            PlayerLeftWhilePlaying?.Invoke(code, userId);
        }
        MembershipReduced?.Invoke(code);
        return Outcome.Success(true);
    }

    private void Remove(Room room, string userId)
    {
        room.Members.RemoveAll(m => m.UserId == userId);
        _activity.Leave(userId, Key(room.Code));
        room.MatchId = null;

        if (room.Members.Count == 0)
        {
            room.Status = RoomStatus.Closed;
            _notifier.Notify(new[] { userId }, "RoomClosed", new { room.Code, Reason = "empty" });
            return;
        }
        var remaining = room.Members[0];
        if (room.OwnerId == userId) room.OwnerId = remaining.UserId;
        room.Members[0] = remaining with { Ready = false };
        room.Status = RoomStatus.Waiting;
        room.LastActivity = _time.GetUtcNow();
        _notifier.Notify(room.MemberIds(), "RoomMemberLeft",
            new { room.Code, UserId = userId, room.OwnerId, Room = room.View() });
    }

    // Gọi định kỳ: phòng chỉ có một người và không hoạt động 30 phút thì đóng.
    public IReadOnlyList<string> CloseIdle()
    {
        var closed = new List<string>();
        lock (_sync)
        {
            var now = _time.GetUtcNow();
            foreach (var room in _rooms.Values)
            {
                if (room.Status is RoomStatus.Closed or RoomStatus.Playing || room.Members.Count != 1
                    || now - room.LastActivity < IdleLimit) continue;
                var userId = room.Members[0].UserId;
                room.Members.Clear();
                room.Status = RoomStatus.Closed;
                _activity.Leave(userId, Key(room.Code));
                _notifier.Notify(new[] { userId }, "RoomClosed", new { room.Code, Reason = "idle" });
                closed.Add(room.Code);
            }
        }
        foreach (var code in closed) MembershipReduced?.Invoke(code);
        return closed;
    }

    // Sẵn sàng và bắt đầu ván là phần tạm thay cho MC-37 để chạy thử được trọn luồng.
    public Outcome<RoomView> SetReady(string userId, string code, bool ready)
    {
        lock (_sync)
        {
            if (!_rooms.TryGetValue(code, out var room) || !room.Has(userId))
                return Fail("NOT_IN_ROOM", "Bạn không ở trong phòng này");
            if (room.Status == RoomStatus.Playing) return Fail("ROOM_PLAYING", "Phòng đang thi đấu");
            var index = room.Members.FindIndex(m => m.UserId == userId);
            room.Members[index] = room.Members[index] with { Ready = ready };
            room.LastActivity = _time.GetUtcNow();
            _notifier.Notify(room.MemberIds(), "RoomReadyChanged", new { room.Code, UserId = userId, Ready = ready });
            return Outcome.Success(room.View());
        }
    }

    internal Outcome<GameSetup> BeginGame(string userId, string code, string matchId)
    {
        lock (_sync)
        {
            if (!_rooms.TryGetValue(code, out var room) || !room.Has(userId))
                return Outcome.Fail<GameSetup>("NOT_IN_ROOM", "Bạn không ở trong phòng này");
            if (room.OwnerId != userId) return Outcome.Fail<GameSetup>("NOT_OWNER", "Chỉ chủ phòng bắt đầu được ván");
            if (room.Status == RoomStatus.Playing) return Outcome.Fail<GameSetup>("ROOM_PLAYING", "Phòng đang thi đấu");
            if (room.Members.Count < 2 || room.Members.Any(m => !m.Ready))
                return Outcome.Fail<GameSetup>("NOT_READY", "Cả hai người chơi cần sẵn sàng");

            var other = room.Members.First(m => m.UserId != userId).UserId;
            var (red, black) = room.OwnerColor == Side.Red ? (userId, other) : (other, userId);
            room.Status = RoomStatus.Playing;
            room.MatchId = matchId;
            return Outcome.Success(new GameSetup(room.Code, red, black, room.TimeMinutes));
        }
    }

    internal void MarkPlaying(string code, string matchId) => SetStatus(code, RoomStatus.Playing, matchId);
    internal void MarkFinished(string code) => SetStatus(code, RoomStatus.Finished, null);
    internal void MarkPaused(string code) => SetStatus(code, RoomStatus.Full, null);

    private void SetStatus(string code, RoomStatus status, string? matchId)
    {
        lock (_sync)
        {
            if (!_rooms.TryGetValue(code, out var room) || room.Status == RoomStatus.Closed) return;
            room.Status = status;
            room.MatchId = matchId;
            room.LastActivity = _time.GetUtcNow();
            if (status != RoomStatus.Playing)
                for (var i = 0; i < room.Members.Count; i++) room.Members[i] = room.Members[i] with { Ready = false };
        }
    }

    public RoomView? Find(string code)
    {
        lock (_sync) return _rooms.TryGetValue(code, out var room) ? room.View() : null;
    }

    // Mã phòng đang mở mà người này là thành viên.
    public string? RoomOf(string userId) =>
        _activity.Current(userId) is { } a && a.StartsWith("room:", StringComparison.Ordinal) ? a[5..] : null;

    public IReadOnlyList<string> MembersOf(string code)
    {
        lock (_sync) return _rooms.TryGetValue(code, out var room) ? room.MemberIds() : Array.Empty<string>();
    }

    public string? MatchOf(string code)
    {
        lock (_sync) return _rooms.TryGetValue(code, out var room) ? room.MatchId : null;
    }

    public void Touch(string code)
    {
        lock (_sync)
        {
            if (_rooms.TryGetValue(code, out var room)) room.LastActivity = _time.GetUtcNow();
        }
    }

    public bool IsMember(string roomId, string userId)
    {
        lock (_sync) return _rooms.TryGetValue(roomId, out var room) && room.Status != RoomStatus.Closed && room.Has(userId);
    }

    public bool IsChatEnabled(string roomId)
    {
        lock (_sync) return _rooms.TryGetValue(roomId, out var room) && room.AllowTextChat;
    }

    private static Outcome<RoomView> Fail(string code, string message, string? field = null) =>
        Outcome.Fail<RoomView>(code, message, field);
    private static Outcome<RoomView> NotFound() => Fail("ROOM_NOT_FOUND", "Không tìm thấy phòng");
    private static Outcome<RoomView> Closed() => Fail("ROOM_CLOSED", "Phòng đã đóng");
    private static Outcome<RoomView> Busy() => Fail("ALREADY_IN_ROOM", "Bạn đang ở phòng hoặc ván khác");
}
