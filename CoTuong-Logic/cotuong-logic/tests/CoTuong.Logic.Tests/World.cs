using CoTuong.Logic.Accounts;
using CoTuong.Logic.Bot;
using CoTuong.Logic.Calls;
using CoTuong.Logic.Chat;
using CoTuong.Logic.Chess;
using CoTuong.Logic.Common;
using CoTuong.Logic.Matches;
using CoTuong.Logic.Rooms;

namespace CoTuong.Logic.Tests;

public sealed class Recorder : INotifier
{
    public readonly List<(string[] To, string Event, object Data)> Events = new();
    public void Notify(IReadOnlyCollection<string> userIds, string eventName, object data)
    {
        lock (Events) Events.Add((userIds.ToArray(), eventName, data));
    }
    public int Count(string name, string? user = null) =>
        Events.Count(e => e.Event == name && (user is null || e.To.Contains(user)));
}

// Bộ dựng đầy đủ các dịch vụ, dùng giờ giả.
public sealed class World
{
    public readonly FakeTime Time = new();
    public readonly Recorder Events = new();
    public readonly ActivityRegistry Activity = new();
    public readonly InMemoryGameStore Games = new();
    public readonly InMemoryBotGameStore BotGames = new();
    public readonly InMemoryChatStore Messages = new();
    public readonly RoomService Rooms;
    public readonly MatchService Matches;
    public readonly RoomChatService Chat;
    public readonly CallService Calls;

    public World(Func<string>? codes = null)
    {
        Rooms = new RoomService(Activity, p => "h:" + p, (h, p) => h == "h:" + p, Events, Time, codes);
        Matches = new MatchService(Rooms, Games, Events, Time);
        var validator = new ChatService(Rooms, new RateLimiter(Time), new BannedWordFilter(() => new[] { "tucam" }));
        Chat = new RoomChatService(validator, Messages, Rooms, Events, id => "Tên " + id, Time);
        Calls = new CallService(Rooms, Matches, Events, Time);
    }

    public BotGameService Bot(IBotEngine? engine = null) =>
        new(BotGames, engine ?? new SimpleBotEngine(new Random(1)), Activity, Time);

    public static CreateRoomRequest Request(string name = "Phòng cờ số 1", RoomType type = RoomType.Public,
        string? password = null, int? minutes = 10, Side color = Side.Red, bool text = true, bool video = true) =>
        new(name, type, password, minutes, color, text, video);

    // Phòng đủ 2 người: "an" là chủ phòng, "binh" vào sau.
    public string FullRoom(int? minutes = 10, string a = "an", string b = "binh", bool text = true, bool video = true)
    {
        var code = Rooms.Create(a, Request(minutes: minutes, text: text, video: video)).Value!.Code;
        Rooms.Join(b, code, null);
        return code;
    }

    public MatchView StartMatch(string code, string a = "an", string b = "binh")
    {
        Rooms.SetReady(a, code, true);
        Rooms.SetReady(b, code, true);
        return Matches.Start(a, code).Value ?? throw new Exception("không bắt đầu được ván");
    }
}
