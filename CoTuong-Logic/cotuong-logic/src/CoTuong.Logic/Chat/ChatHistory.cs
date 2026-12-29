using CoTuong.Logic.Common;
using CoTuong.Logic.Rooms;

namespace CoTuong.Logic.Chat;

public sealed record ChatMessage(long Id, string RoomCode, string? MatchId, string SenderId, string Text,
    DateTimeOffset SentAt, bool Recalled);

// Dữ liệu trả cho client. Tin đã thu hồi không kèm nội dung gốc.
public sealed record ChatMessageView(long Id, string SenderId, string SenderName, string Text,
    DateTimeOffset SentAt, bool Recalled);

// Cài bằng database của dự án, đánh chỉ mục theo (phòng, Id) (MC-119).
public interface IChatStore
{
    ChatMessage Add(ChatMessage message); // tự gán Id tăng dần
    ChatMessage? Get(string roomCode, long id);
    void Update(ChatMessage message);
    // Tối đa `count` tin mới nhất có Id nhỏ hơn beforeId, sắp từ cũ đến mới.
    IReadOnlyList<ChatMessage> Latest(string roomCode, long? beforeId, int count);
}

public sealed class InMemoryChatStore : IChatStore
{
    private readonly object _sync = new();
    private readonly Dictionary<string, List<ChatMessage>> _rooms = new(StringComparer.OrdinalIgnoreCase);
    private long _lastId;

    public ChatMessage Add(ChatMessage message)
    {
        lock (_sync)
        {
            var saved = message with { Id = ++_lastId };
            if (!_rooms.TryGetValue(saved.RoomCode, out var list)) _rooms[saved.RoomCode] = list = new();
            list.Add(saved);
            return saved;
        }
    }

    public ChatMessage? Get(string roomCode, long id)
    {
        lock (_sync) return _rooms.GetValueOrDefault(roomCode)?.FirstOrDefault(m => m.Id == id);
    }

    public void Update(ChatMessage message)
    {
        lock (_sync)
        {
            var list = _rooms[message.RoomCode];
            list[list.FindIndex(m => m.Id == message.Id)] = message;
        }
    }

    public IReadOnlyList<ChatMessage> Latest(string roomCode, long? beforeId, int count)
    {
        lock (_sync)
        {
            return _rooms.TryGetValue(roomCode, out var list)
                ? list.Where(m => beforeId is null || m.Id < beforeId).TakeLast(count).ToList()
                : new List<ChatMessage>();
        }
    }
}

// MC-103 (gửi realtime), MC-128 (lịch sử, phân trang), MC-131 (thu hồi).
public sealed class RoomChatService
{
    public const int FirstPage = 100;
    public const int OlderPage = 50;
    public static readonly TimeSpan RecallWindow = TimeSpan.FromMinutes(5);
    public const string RecalledText = "Tin nhắn đã được thu hồi";

    private readonly object _sync = new();
    private readonly ChatService _validator;
    private readonly IChatStore _store;
    private readonly RoomService _rooms;
    private readonly INotifier _notifier;
    private readonly Func<string, string> _displayName;
    private readonly TimeProvider _time;

    public RoomChatService(ChatService validator, IChatStore store, RoomService rooms, INotifier? notifier = null,
        Func<string, string>? displayName = null, TimeProvider? time = null)
    {
        _validator = validator;
        _store = store;
        _rooms = rooms;
        _notifier = notifier ?? new NullNotifier();
        _displayName = displayName ?? (id => id);
        _time = time ?? TimeProvider.System;
    }

    public Outcome<ChatMessageView> Send(string userId, string roomCode, string? raw)
    {
        var code = roomCode.ToUpperInvariant();
        // Khóa này giữ cho thứ tự lưu và thứ tự phát giống nhau trên mọi máy.
        lock (_sync)
        {
            var checkedText = _validator.Process(code, userId, raw);
            if (!checkedText.Ok)
                return Outcome.Fail<ChatMessageView>(Code(checkedText.Error), checkedText.Message!);
            // Lưu xong rồi mới phát.
            var saved = _store.Add(new ChatMessage(0, code, _rooms.MatchOf(code), userId, checkedText.Text!,
                _time.GetUtcNow(), false));
            _rooms.Touch(code);
            var view = View(saved);
            _notifier.Notify(_rooms.MembersOf(code), "ChatMessage", view);
            return Outcome.Success(view);
        }
    }

    // beforeId = null: 100 tin mới nhất; có beforeId: thêm 50 tin cũ hơn.
    public Outcome<IReadOnlyList<ChatMessageView>> History(string userId, string roomCode, long? beforeId = null)
    {
        var code = roomCode.ToUpperInvariant();
        lock (_sync)
        {
            if (!_rooms.IsMember(code, userId))
                return Outcome.Fail<IReadOnlyList<ChatMessageView>>("NOT_IN_ROOM", "Bạn không ở trong phòng này");
            var page = _store.Latest(code, beforeId, beforeId is null ? FirstPage : OlderPage);
            return Outcome.Success<IReadOnlyList<ChatMessageView>>(page.Select(View).ToList());
        }
    }

    public Outcome<ChatMessageView> Recall(string userId, string roomCode, long messageId)
    {
        var code = roomCode.ToUpperInvariant();
        lock (_sync)
        {
            if (!_rooms.IsMember(code, userId))
                return Outcome.Fail<ChatMessageView>("NOT_IN_ROOM", "Bạn không ở trong phòng này");
            if (_store.Get(code, messageId) is not { } message)
                return Outcome.Fail<ChatMessageView>("MESSAGE_NOT_FOUND", "Không tìm thấy tin nhắn");
            if (message.SenderId != userId)
                return Outcome.Fail<ChatMessageView>("NOT_YOUR_MESSAGE", "Chỉ người gửi mới thu hồi được tin");
            if (message.Recalled) return Outcome.Success(View(message));
            if (_time.GetUtcNow() - message.SentAt > RecallWindow)
                return Outcome.Fail<ChatMessageView>("RECALL_EXPIRED", "Đã quá 5 phút, không thu hồi được");

            message = message with { Recalled = true }; // giữ bản ghi, không trả nội dung nữa
            _store.Update(message);
            var view = View(message);
            _notifier.Notify(_rooms.MembersOf(code), "ChatRecalled", view);
            return Outcome.Success(view);
        }
    }

    private static string Code(ChatError error) => error switch
    {
        ChatError.NotInRoom => "NOT_IN_ROOM",
        ChatError.ChatDisabled => "CHAT_DISABLED",
        ChatError.Empty => "EMPTY",
        ChatError.TooLong => "TOO_LONG",
        _ => "RATE_LIMITED"
    };

    private ChatMessageView View(ChatMessage m) => new(m.Id, m.SenderId, _displayName(m.SenderId),
        m.Recalled ? RecalledText : m.Text, m.SentAt, m.Recalled);
}
