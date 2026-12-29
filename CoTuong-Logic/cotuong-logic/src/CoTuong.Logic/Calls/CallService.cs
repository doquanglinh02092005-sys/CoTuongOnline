using CoTuong.Logic.Common;
using CoTuong.Logic.Matches;
using CoTuong.Logic.Rooms;

namespace CoTuong.Logic.Calls;

public enum CallKind { Voice, Video }
public enum CallState { Ringing, Active }

public sealed record CallView(string Id, string RoomCode, string CallerId, string CalleeId, CallKind Kind,
    CallState State, DateTimeOffset RingExpiresAt);

// MC-135: mời, chấp nhận, từ chối, hủy, kết thúc cuộc gọi. Mỗi phòng tối đa một cuộc gọi.
// Không ghi tiếng/hình; server chỉ chuyển tiếp tín hiệu WebRTC giữa hai người.
public sealed class CallService
{
    public static readonly TimeSpan RingTimeout = TimeSpan.FromSeconds(30);

    private readonly object _sync = new();
    private readonly Dictionary<string, CallView> _byRoom = new(StringComparer.OrdinalIgnoreCase);
    private readonly RoomService _rooms;
    private readonly INotifier _notifier;
    private readonly TimeProvider _time;

    public CallService(RoomService rooms, MatchService matches, INotifier? notifier = null, TimeProvider? time = null)
    {
        _rooms = rooms;
        _notifier = notifier ?? new NullNotifier();
        _time = time ?? TimeProvider.System;
        rooms.MembershipReduced += EndForRoom; // rời phòng hoặc đóng phòng thì cuộc gọi tự kết thúc
        matches.GameStopped += EndForRoom;     // kết thúc hoặc tạm dừng ván cũng vậy
    }

    public Outcome<CallView> Invite(string userId, string roomCode, CallKind kind)
    {
        lock (_sync)
        {
            var room = _rooms.Find(roomCode);
            if (room is null || !_rooms.IsMember(roomCode, userId)) return Fail("NOT_IN_ROOM", "Bạn không ở trong phòng này");
            if (!Enum.IsDefined(kind)) return Fail("KIND_INVALID", "Loại cuộc gọi không hợp lệ");
            if (!room.AllowVideoChat) return Fail("CALL_DISABLED", "Phòng này không cho phép gọi");
            if (room.Members.Count < 2) return Fail("NOT_ENOUGH_PLAYERS", "Cần đủ 2 người mới gọi được");
            Expire(room.Code);
            if (_byRoom.ContainsKey(room.Code)) return Fail("CALL_EXISTS", "Phòng đang có một cuộc gọi");

            var callee = room.Members.First(m => m.UserId != userId).UserId;
            var call = new CallView(Guid.NewGuid().ToString("N"), room.Code, userId, callee, kind,
                CallState.Ringing, _time.GetUtcNow() + RingTimeout);
            _byRoom[room.Code] = call;
            _notifier.Notify(new[] { callee }, "CallInvite", call);
            return Outcome.Success(call);
        }
    }

    public Outcome<CallView> Accept(string userId, string callId)
    {
        lock (_sync)
        {
            if (Find(userId, callId) is not { } call) return NotFound();
            if (call.CalleeId != userId || call.State != CallState.Ringing) return NotAllowed();
            call = call with { State = CallState.Active };
            _byRoom[call.RoomCode] = call;
            _notifier.Notify(new[] { call.CallerId, call.CalleeId }, "CallAccepted", call);
            return Outcome.Success(call);
        }
    }

    // Người nhận từ chối khi đang đổ chuông.
    public Outcome<CallView> Reject(string userId, string callId) =>
        Stop(userId, callId, c => c.CalleeId == userId && c.State == CallState.Ringing, "CallRejected");

    // Người gọi hủy khi chưa được trả lời.
    public Outcome<CallView> Cancel(string userId, string callId) =>
        Stop(userId, callId, c => c.CallerId == userId && c.State == CallState.Ringing, "CallCancelled");

    // Một trong hai bên kết thúc cuộc gọi đang diễn ra.
    public Outcome<CallView> End(string userId, string callId) =>
        Stop(userId, callId, c => c.State == CallState.Active, "CallEnded");

    // Chuyển tiếp SDP/ICE cho bên kia, chỉ khi cuộc gọi đã được chấp nhận.
    public Outcome<CallView> Signal(string userId, string callId, string payload)
    {
        lock (_sync)
        {
            if (Find(userId, callId) is not { } call) return NotFound();
            if (call.State != CallState.Active) return NotAllowed();
            if (string.IsNullOrEmpty(payload) || payload.Length > 20_000) return Fail("SIGNAL_INVALID", "Dữ liệu tín hiệu không hợp lệ");
            var other = call.CallerId == userId ? call.CalleeId : call.CallerId;
            _notifier.Notify(new[] { other }, "CallSignal", new { call.Id, Payload = payload });
            return Outcome.Success(call);
        }
    }

    // Gọi định kỳ: đổ chuông quá 30 giây thì "Không trả lời".
    public void Tick()
    {
        lock (_sync)
        {
            foreach (var code in _byRoom.Keys.ToList()) Expire(code);
        }
    }

    // Kết thúc ván, rời phòng, đóng phòng.
    public void EndForRoom(string roomCode)
    {
        lock (_sync)
        {
            if (!_byRoom.Remove(roomCode, out var call)) return;
            _notifier.Notify(new[] { call.CallerId, call.CalleeId }, "CallEnded", call);
        }
    }

    private Outcome<CallView> Stop(string userId, string callId, Func<CallView, bool> allowed, string eventName)
    {
        lock (_sync)
        {
            if (Find(userId, callId) is not { } call) return NotFound();
            if (!allowed(call)) return NotAllowed();
            _byRoom.Remove(call.RoomCode);
            var other = call.CallerId == userId ? call.CalleeId : call.CallerId;
            _notifier.Notify(new[] { other }, eventName, call);
            return Outcome.Success(call);
        }
    }

    private CallView? Find(string userId, string callId)
    {
        var call = _byRoom.Values.FirstOrDefault(c => c.Id == callId && (c.CallerId == userId || c.CalleeId == userId));
        if (call is null) return null;
        Expire(call.RoomCode);
        return _byRoom.GetValueOrDefault(call.RoomCode) is { } current && current.Id == callId ? current : null;
    }

    private void Expire(string roomCode)
    {
        if (!_byRoom.TryGetValue(roomCode, out var call) || call.State != CallState.Ringing
            || _time.GetUtcNow() < call.RingExpiresAt) return;
        _byRoom.Remove(roomCode);
        _notifier.Notify(new[] { call.CallerId, call.CalleeId }, "CallNoAnswer",
            new { call.Id, Message = "Không trả lời" });
    }

    private static Outcome<CallView> Fail(string code, string message) => Outcome.Fail<CallView>(code, message);
    private static Outcome<CallView> NotFound() => Fail("CALL_NOT_FOUND", "Không tìm thấy cuộc gọi");
    private static Outcome<CallView> NotAllowed() => Fail("CALL_NOT_ALLOWED", "Không thực hiện được với cuộc gọi này");
}
