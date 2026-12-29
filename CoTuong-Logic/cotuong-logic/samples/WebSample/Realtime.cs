using System.Security.Claims;
using System.Threading.Channels;
using CoTuong.Logic.Bot;
using CoTuong.Logic.Calls;
using CoTuong.Logic.Chat;
using CoTuong.Logic.Common;
using CoTuong.Logic.Matches;
using CoTuong.Logic.Rooms;
using Microsoft.AspNetCore.SignalR;

namespace WebSample;

public sealed class GameHub : Hub
{
    private readonly RoomChatService _chat;

    public GameHub(RoomChatService chat) => _chat = chat;

    // Người gửi lấy từ phiên đăng nhập, không nhận từ client.
    public void SendMessage(string roomCode, string text)
    {
        var userId = Context.UserIdentifier ?? throw new HubException("Bạn chưa đăng nhập");
        var result = _chat.Send(userId, roomCode, text);
        if (!result.Ok) throw new HubException(result.Error!.Message);
    }
}

// Một vòng lặp duy nhất gửi lần lượt, nên mọi máy nhận sự kiện đúng thứ tự phát sinh.
public sealed class HubNotifier : BackgroundService, INotifier
{
    private readonly Channel<(string[] Users, string Event, object Data)> _queue =
        Channel.CreateUnbounded<(string[], string, object)>();
    private readonly IHubContext<GameHub> _hub;
    private readonly ILogger<HubNotifier> _log;

    public HubNotifier(IHubContext<GameHub> hub, ILogger<HubNotifier> log)
    {
        _hub = hub;
        _log = log;
    }

    public void Notify(IReadOnlyCollection<string> userIds, string eventName, object data) =>
        _queue.Writer.TryWrite((userIds.ToArray(), eventName, data));

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        await foreach (var (users, name, data) in _queue.Reader.ReadAllAsync(stoppingToken))
        {
            try { await _hub.Clients.Users(users).SendAsync(name, data, stoppingToken); }
            catch (Exception ex) when (ex is not OperationCanceledException) { _log.LogWarning(ex, "Không gửi được {Event}", name); }
        }
    }
}

// Mỗi giây: hết giờ, đề nghị hòa hết hạn, đổ chuông quá 30 giây, phòng bỏ không.
public sealed class Ticker(MatchService matches, BotGameService bots, CallService calls, RoomService rooms,
    ILogger<Ticker> log) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        using var timer = new PeriodicTimer(TimeSpan.FromSeconds(1));
        while (await timer.WaitForNextTickAsync(stoppingToken))
        {
            try
            {
                matches.Tick();
                bots.Tick();
                calls.Tick();
                rooms.CloseIdle();
            }
            catch (Exception ex) { log.LogError(ex, "Lỗi tác vụ định kỳ"); }
        }
    }
}
