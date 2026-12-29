using CoTuong.Logic.Chess;

namespace CoTuong.Logic.Rooms;

public enum RoomType { Public, Private }

// MC-33: đang chờ, đủ người, đang thi đấu, kết thúc ván, đã đóng.
public enum RoomStatus { Waiting, Full, Playing, Finished, Closed }

public sealed record CreateRoomRequest(string? Name, RoomType Type, string? Password, int? TimeMinutes,
    Side OwnerColor, bool AllowTextChat, bool AllowVideoChat);

public sealed record RoomMember(string UserId, bool Ready);

// Dữ liệu trả cho client: không bao giờ có mật khẩu.
public sealed record RoomView(string Code, string Name, RoomType Type, RoomStatus Status, int? TimeMinutes,
    Side OwnerColor, bool AllowTextChat, bool AllowVideoChat, string OwnerId,
    IReadOnlyList<RoomMember> Members, DateTimeOffset CreatedAt);

public sealed record GameSetup(string RoomCode, string RedId, string BlackId, int? TimeMinutes);

internal sealed class Room
{
    public required string Code { get; init; }
    public required string Name { get; init; }
    public required RoomType Type { get; init; }
    public string? PasswordHash { get; init; }
    public int? TimeMinutes { get; init; }
    public Side OwnerColor { get; set; }
    public bool AllowTextChat { get; init; }
    public bool AllowVideoChat { get; init; }
    public required string OwnerId { get; set; }
    public List<RoomMember> Members { get; } = new();
    public RoomStatus Status { get; set; } = RoomStatus.Waiting;
    public DateTimeOffset CreatedAt { get; init; }
    public DateTimeOffset LastActivity { get; set; }
    public string? MatchId { get; set; }

    public bool Has(string userId) => Members.Any(m => m.UserId == userId);
    public string[] MemberIds() => Members.Select(m => m.UserId).ToArray();

    public RoomView View() => new(Code, Name, Type, Status, TimeMinutes, OwnerColor, AllowTextChat,
        AllowVideoChat, OwnerId, Members.ToArray(), CreatedAt);
}
