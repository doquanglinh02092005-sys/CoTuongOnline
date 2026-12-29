using System.Text.Json.Serialization;
using CoTuong.Logic.Accounts;
using CoTuong.Logic.Bot;
using CoTuong.Logic.Calls;
using CoTuong.Logic.Chat;
using CoTuong.Logic.Common;
using CoTuong.Logic.Matches;
using CoTuong.Logic.Rooms;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Identity;
using Microsoft.AspNetCore.SignalR;
using Microsoft.Extensions.FileProviders;
using WebSample;

var builder = WebApplication.CreateBuilder(args);
var config = builder.Configuration;
var services = builder.Services;
var webRoot = builder.Environment.WebRootPath ?? Path.Combine(builder.Environment.ContentRootPath, "wwwroot");

// MC-115: chế độ chỉ chạy trang thử WebRTC, dùng khi mở ra internet (tunnel) để thử 2 mạng khác nhau.
// Không có API, Hub, đăng nhập giả hay tệp người dùng tải lên.
if (config.GetValue<bool>("Poc:Only"))
{
    var poc = builder.Build();
    poc.UseStaticFiles(new StaticFileOptions
    {
        FileProvider = new PhysicalFileProvider(Path.Combine(webRoot, "poc")),
        RequestPath = "/poc"
    });
    poc.MapPoc(poc.Configuration);
    poc.Run();
    return;
}

// Enum gửi/nhận dạng chữ ("Red", "Video"...).
services.ConfigureHttpJsonOptions(o => o.SerializerOptions.Converters.Add(new JsonStringEnumConverter()));
services.AddSignalR().AddJsonProtocol(o => o.PayloadSerializerOptions.Converters.Add(new JsonStringEnumConverter()));

// Đăng nhập thử, chỉ ở Development. Khi ghép vào dự án: thay bằng JWT (MC-62, MC-63).
if (!builder.Environment.IsDevelopment())
    throw new InvalidOperationException("Mẫu này dùng đăng nhập giả, chỉ chạy ở môi trường Development. Thay bằng xác thực thật trước khi triển khai.");
services.AddAuthentication(DemoAuthHandler.SchemeName)
    .AddScheme<AuthenticationSchemeOptions, DemoAuthHandler>(DemoAuthHandler.SchemeName, null);
services.AddAuthorization();

// Kho InMemory: THAY bằng database của dự án.
services.AddSingleton<IAccountStore, InMemoryAccountStore>();
services.AddSingleton<IOtpStore, InMemoryOtpStore>();
services.AddSingleton<IGameStore, InMemoryGameStore>();
services.AddSingleton<IBotGameStore, InMemoryBotGameStore>();
services.AddSingleton<IChatStore, InMemoryChatStore>();

// Tài khoản.
var hasher = new PasswordHasher<object>();
string Hash(string password) => hasher.HashPassword(new object(), password);
bool Verify(string hash, string password) =>
    hasher.VerifyHashedPassword(new object(), hash, password) != PasswordVerificationResult.Failed;
services.AddSingleton<IAvatarStorage>(new FileAvatarStorage(Path.Combine(webRoot, "avatars")));
services.AddSingleton<AvatarService>();
services.AddSingleton<IEmailSender>(new SmtpEmailSender(config.GetSection("Smtp").Get<SmtpOptions>() ?? new SmtpOptions()));
services.AddSingleton(sp => new RegistrationService(sp.GetRequiredService<IAccountStore>(), Hash,
    sp.GetRequiredService<AvatarService>()));
services.AddSingleton(sp => new OtpService(sp.GetRequiredService<IAccountStore>(),
    sp.GetRequiredService<IOtpStore>(), sp.GetRequiredService<IEmailSender>()));
services.AddSingleton(sp => new ProfileService(sp.GetRequiredService<IAccountStore>()));

// Phòng, ván, chat, đấu máy, cuộc gọi.
services.AddSingleton<HubNotifier>();
services.AddSingleton<INotifier>(sp => sp.GetRequiredService<HubNotifier>());
services.AddHostedService(sp => sp.GetRequiredService<HubNotifier>());
services.AddSingleton<ActivityRegistry>();
services.AddSingleton(sp => new RoomService(sp.GetRequiredService<ActivityRegistry>(), Hash, Verify,
    sp.GetRequiredService<INotifier>()));
services.AddSingleton(sp => new MatchService(sp.GetRequiredService<RoomService>(),
    sp.GetRequiredService<IGameStore>(), sp.GetRequiredService<INotifier>()));
services.AddSingleton(sp => new CallService(sp.GetRequiredService<RoomService>(),
    sp.GetRequiredService<MatchService>(), sp.GetRequiredService<INotifier>()));
// Danh sách từ cấm đọc từ appsettings.json, tự nạp lại khi file đổi.
services.AddSingleton(new BannedWordFilter(
    () => config.GetSection("Chat:BannedWords").GetChildren().Select(c => c.Value ?? "")));
services.AddSingleton(sp => new ChatService(sp.GetRequiredService<RoomService>(), new RateLimiter(),
    sp.GetRequiredService<BannedWordFilter>()));
services.AddSingleton(sp =>
{
    var accounts = sp.GetRequiredService<IAccountStore>();
    return new RoomChatService(sp.GetRequiredService<ChatService>(), sp.GetRequiredService<IChatStore>(),
        sp.GetRequiredService<RoomService>(), sp.GetRequiredService<INotifier>(),
        id => accounts.Find(id)?.Username ?? id);
});
services.AddSingleton<IBotEngine>(new SimpleBotEngine()); // THAY bằng thuật toán của nhóm (MC-107)
services.AddSingleton(sp => new BotGameService(sp.GetRequiredService<IBotGameStore>(),
    sp.GetRequiredService<IBotEngine>(), sp.GetRequiredService<ActivityRegistry>()));
services.AddHostedService<Ticker>();

var app = builder.Build();
app.Services.GetRequiredService<CallService>(); // đăng ký sự kiện tắt cuộc gọi ngay từ đầu

app.UseDefaultFiles();
app.UseStaticFiles(new StaticFileOptions
{
    // Ảnh người dùng tải lên: không để trình duyệt tự đoán kiểu nội dung.
    OnPrepareResponse = c => c.Context.Response.Headers.XContentTypeOptions = "nosniff"
});
app.UseAuthentication();
app.UseAuthorization();

app.MapHub<GameHub>("/hubs/game").RequireAuthorization();
app.MapAccounts();
app.MapRooms();
app.MapGames();

// MC-115: trang thử WebRTC.
if (config.GetValue<bool>("Poc:Enabled")) app.MapPoc(config);
app.Run();
