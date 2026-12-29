using System.Net.WebSockets;

namespace WebSample;

public static class PocEndpoints
{
    public static void MapPoc(this WebApplication app, IConfiguration config)
    {
        app.UseWebSockets();
        app.Map("/poc/ws", new PocSignaling().Handle);
        // Máy chủ STUN/TURN lấy từ cấu hình (biến môi trường), không ghi cứng trong trang.
        app.MapGet("/poc/ice-config", () => new
        {
            iceServers = config.GetSection("Poc:IceServers").GetChildren().Select(s => new
            {
                urls = s["Urls"], username = s["Username"], credential = s["Credential"]
            })
        });
    }
}

// MC-115: chuyển tiếp tín hiệu WebRTC giữa đúng 2 máy cùng nhập một mã. Trang thử, không gắn với ván cờ
// và không có đăng nhập, nên chỉ bật khi cấu hình Poc:Enabled hoặc Poc:Only = true.
public sealed class PocSignaling
{
    private sealed record Peer(WebSocket Socket, SemaphoreSlim SendLock);

    private readonly object _sync = new();
    private readonly Dictionary<string, List<Peer>> _rooms = new();

    public async Task Handle(HttpContext context)
    {
        var room = context.Request.Query["room"].ToString();
        if (!context.WebSockets.IsWebSocketRequest || room.Length is < 4 or > 40)
        {
            context.Response.StatusCode = 400;
            return;
        }
        using var socket = await context.WebSockets.AcceptWebSocketAsync();
        var peer = new Peer(socket, new SemaphoreSlim(1, 1));
        Peer? other;
        lock (_sync)
        {
            if (!_rooms.TryGetValue(room, out var peers)) _rooms[room] = peers = new();
            if (peers.Count >= 2) other = peer; // phòng đầy
            else
            {
                other = peers.FirstOrDefault();
                peers.Add(peer);
            }
        }
        if (other == peer)
        {
            await socket.CloseAsync(WebSocketCloseStatus.PolicyViolation, "full", context.RequestAborted);
            return;
        }
        // Máy vào sau là máy tạo offer.
        if (other is not null) await Send(peer, "{\"type\":\"start\"}"u8.ToArray());

        var buffer = new byte[64 * 1024];
        try
        {
            while (socket.State == WebSocketState.Open)
            {
                var length = 0;
                ValueWebSocketReceiveResult result;
                do
                {
                    if (length == buffer.Length) return;
                    result = await socket.ReceiveAsync(buffer.AsMemory(length), context.RequestAborted);
                    length += result.Count;
                } while (!result.EndOfMessage);
                if (result.MessageType == WebSocketMessageType.Close) break;
                if (Other(room, peer) is { } target) await Send(target, buffer[..length]);
            }
        }
        catch (Exception ex) when (ex is WebSocketException or OperationCanceledException) { }
        finally
        {
            var target = Other(room, peer);
            lock (_sync)
            {
                if (_rooms.TryGetValue(room, out var peers) && peers.Remove(peer) && peers.Count == 0) _rooms.Remove(room);
            }
            if (target is not null) await Send(target, "{\"type\":\"bye\"}"u8.ToArray());
        }
    }

    private Peer? Other(string room, Peer me)
    {
        lock (_sync) return _rooms.GetValueOrDefault(room)?.FirstOrDefault(p => p != me);
    }

    private static async Task Send(Peer peer, byte[] data)
    {
        await peer.SendLock.WaitAsync();
        try
        {
            if (peer.Socket.State == WebSocketState.Open)
                await peer.Socket.SendAsync(data, WebSocketMessageType.Text, true, CancellationToken.None);
        }
        catch (WebSocketException) { }
        finally { peer.SendLock.Release(); }
    }
}
