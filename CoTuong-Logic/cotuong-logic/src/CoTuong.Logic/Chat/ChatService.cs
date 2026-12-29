namespace CoTuong.Logic.Chat;

// Nối với dữ liệu phòng thật của dự án (MC-117).
public interface IRoomChatPolicy
{
    bool IsMember(string roomId, string userId);
    bool IsChatEnabled(string roomId);
}

public enum ChatError { None, NotInRoom, ChatDisabled, Empty, TooLong, RateLimited }

public sealed record ChatResult(ChatError Error, string? Text, string? Message)
{
    public bool Ok => Error == ChatError.None;
}

public sealed class ChatService
{
    private readonly IRoomChatPolicy _rooms;
    private readonly RateLimiter _limiter;
    private readonly BannedWordFilter _filter;

    public ChatService(IRoomChatPolicy rooms, RateLimiter limiter, BannedWordFilter filter)
    {
        _rooms = rooms;
        _limiter = limiter;
        _filter = filter;
    }

    // Dùng chung cho tin gõ tay, emoji và câu chat nhanh. Chỉ lưu/gửi Text khi Ok.
    public ChatResult Process(string roomId, string userId, string? raw)
    {
        if (!_rooms.IsMember(roomId, userId)) return Fail(ChatError.NotInRoom, "Bạn không ở trong phòng này");
        if (!_rooms.IsChatEnabled(roomId)) return Fail(ChatError.ChatDisabled, "Phòng này đã tắt chat");
        if (raw is { Length: > ChatSanitizer.MaxRawLength }) return TooLong();

        var text = ChatSanitizer.Clean(raw ?? "");
        if (text.Length == 0) return Fail(ChatError.Empty, "Tin nhắn không được để trống");
        if (ChatSanitizer.Length(text) > ChatSanitizer.MaxLength) return TooLong();
        if (!_limiter.TryAcquire(userId)) return Fail(ChatError.RateLimited, "Bạn gửi nhanh quá, đợi chút nhé");

        var filtered = _filter.Filter(text);
        // "***" có thể dài hơn từ cấm 1-2 ký tự, cắt để không vượt 500.
        if (ChatSanitizer.Length(filtered) > ChatSanitizer.MaxLength)
            filtered = string.Concat(filtered.EnumerateRunes().Take(ChatSanitizer.MaxLength).Select(r => r.ToString()));
        return new ChatResult(ChatError.None, filtered, null);
    }

    private static ChatResult TooLong() => Fail(ChatError.TooLong, "Tin nhắn tối đa 500 ký tự");

    private static ChatResult Fail(ChatError error, string message) => new(error, null, message);
}
