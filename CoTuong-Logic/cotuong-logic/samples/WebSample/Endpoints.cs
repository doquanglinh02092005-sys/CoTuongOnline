using System.Security.Claims;
using CoTuong.Logic.Accounts;
using CoTuong.Logic.Bot;
using CoTuong.Logic.Calls;
using CoTuong.Logic.Chat;
using CoTuong.Logic.Chess;
using CoTuong.Logic.Common;
using CoTuong.Logic.Matches;
using CoTuong.Logic.Rooms;

namespace WebSample;

public record EmailRequest(string? Email);
public record VerifyRequest(string? Email, string? Code);
public record JoinRequest(string? Password);
public record ReadyRequest(bool Ready);
public record MoveRequest(int FromRow, int FromCol, int ToRow, int ToCol);
public record AnswerRequest(bool Accept);
public record SendRequest(string? Text);
public record BotCreateRequest(BotLevel Level, Side PlayerColor, int? TimeMinutes, bool DiscardExisting);
public record CallRequest(CallKind Kind);
public record SignalRequest(string Payload);

public static class Endpoints
{
    private static string Me(this ClaimsPrincipal user) => user.FindFirstValue(ClaimTypes.NameIdentifier)!;

    // Đổi kết quả nghiệp vụ thành HTTP: mã lỗi giữ nguyên để FE phân biệt.
    private static IResult Reply<T>(Outcome<T> outcome)
    {
        if (outcome.Ok) return Results.Ok(outcome.Value);
        var e = outcome.Error!;
        var status = e.Code switch
        {
            "NOT_FOUND" or "ROOM_NOT_FOUND" or "CALL_NOT_FOUND" or "MESSAGE_NOT_FOUND" => 404,
            "NOT_IN_ROOM" or "NOT_OWNER" or "NOT_YOUR_MESSAGE" => 403,
            "UNFINISHED_GAME" or "ALREADY_IN_ROOM" => 409,
            "RATE_LIMITED" => 429,
            _ => 400
        };
        return Results.Json(new { code = e.Code, message = e.Message, field = e.Field }, statusCode: status);
    }

    public static void MapAccounts(this IEndpointRouteBuilder app)
    {
        // MC-7: đăng ký rồi gửi OTP.
        app.MapPost("/api/auth/register", async (RegistrationRequest request, RegistrationService registration, OtpService otp) =>
        {
            var result = registration.Register(request);
            if (!result.Ok) return Results.BadRequest(new { errors = result.Errors });
            var sent = await otp.SendAsync(result.AccountId!, OtpPurpose.Activation);
            var body = new { accountId = result.AccountId, email = request.Email!.Trim(), otpStatus = sent.Status.ToString(), message = sent.Message };
            // Gửi thư lỗi: tài khoản chưa kích hoạt, FE sang màn hình OTP để bấm gửi lại.
            return sent.Ok ? Results.Ok(body) : Results.Json(body, statusCode: 502);
        });
        // MC-8: kích hoạt bằng email + mã 6 số.
        app.MapPost("/api/auth/verify-otp", async (VerifyRequest request, IAccountStore accounts, OtpService otp) =>
            accounts.FindByEmail(request.Email?.Trim() ?? "") is { } account
                ? Otp(await otp.VerifyAsync(account.Id, OtpPurpose.Activation, request.Code?.Trim()))
                : NoAccount());
        app.MapPost("/api/auth/resend-otp", async (EmailRequest request, IAccountStore accounts, OtpService otp) =>
            accounts.FindByEmail(request.Email?.Trim() ?? "") is { } account
                ? Otp(await otp.SendAsync(account.Id, OtpPurpose.Activation))
                : NoAccount());

        var me = app.MapGroup("/api/me").RequireAuthorization();
        // MC-65: hồ sơ của chính mình.
        me.MapGet("/profile", (ClaimsPrincipal user, ProfileService profiles) =>
            profiles.Get(user.Me()) is { } profile ? Results.Ok(profile) : Results.NotFound());
        me.MapPut("/profile", (ClaimsPrincipal user, ProfileUpdate update, ProfileService profiles) =>
        {
            var result = profiles.Update(user.Me(), update);
            return result.Ok ? Results.Ok(result.Profile) : Results.BadRequest(new { errors = result.Errors });
        });
        // MC-66: thân yêu cầu là chính tệp ảnh. Đọc tối đa hơn giới hạn 1 byte để phát hiện quá cỡ.
        me.MapPut("/avatar", async (HttpRequest request, ClaimsPrincipal user, AvatarService avatars) =>
        {
            var buffer = new byte[AvatarService.MaxBytes + 1];
            var read = await request.Body.ReadAtLeastAsync(buffer, buffer.Length, throwOnEndOfStream: false);
            var result = avatars.Upload(user.Me(), buffer[..read]);
            return result.Ok ? Results.Ok(new { avatarUrl = result.Value }) : Reply(result);
        });
        me.MapDelete("/avatar", (ClaimsPrincipal user, AvatarService avatars) =>
        {
            var result = avatars.Remove(user.Me());
            return result.Ok ? Results.Ok(new { avatarUrl = result.Value }) : Reply(result);
        });
    }

    private static IResult NoAccount() =>
        Results.Json(new { status = "AccountNotFound", message = "Không tìm thấy tài khoản" }, statusCode: 400);

    private static IResult Otp(OtpResult r)
    {
        var body = new { status = r.Status.ToString(), r.Message, r.RetryAfterSeconds, r.AttemptsLeft };
        return r.Ok ? Results.Ok(body) : Results.Json(body, statusCode: r.Status == OtpStatus.SendFailed ? 502 : 400);
    }

    public static void MapRooms(this IEndpointRouteBuilder app)
    {
        var rooms = app.MapGroup("/api/rooms").RequireAuthorization();
        rooms.MapPost("/", (ClaimsPrincipal user, CreateRoomRequest request, RoomService s) => Reply(s.Create(user.Me(), request)));
        rooms.MapGet("/", (RoomService s, string? search, RoomStatus? status, int? time) => s.List(search, status, time));
        rooms.MapPost("/{code}/join", (ClaimsPrincipal user, string code, JoinRequest body, RoomService s) =>
            Reply(s.Join(user.Me(), code, body.Password)));
        rooms.MapPost("/{code}/leave", (ClaimsPrincipal user, string code, RoomService s) => Reply(s.Leave(user.Me(), code)));
        rooms.MapPost("/{code}/ready", (ClaimsPrincipal user, string code, ReadyRequest body, RoomService s) =>
            Reply(s.SetReady(user.Me(), code, body.Ready)));
        rooms.MapPost("/{code}/start", (ClaimsPrincipal user, string code, MatchService m) => Reply(m.Start(user.Me(), code)));

        // MC-103, MC-128, MC-131.
        rooms.MapGet("/{code}/messages", (ClaimsPrincipal user, string code, long? before, RoomChatService chat) =>
            Reply(chat.History(user.Me(), code, before)));
        rooms.MapPost("/{code}/messages", (ClaimsPrincipal user, string code, SendRequest body, RoomChatService chat) =>
            Reply(chat.Send(user.Me(), code, body.Text)));
        rooms.MapDelete("/{code}/messages/{id:long}", (ClaimsPrincipal user, string code, long id, RoomChatService chat) =>
            Reply(chat.Recall(user.Me(), code, id)));

        // MC-135.
        rooms.MapPost("/{code}/calls", (ClaimsPrincipal user, string code, CallRequest body, CallService c) =>
            Reply(c.Invite(user.Me(), code, body.Kind)));
        var calls = app.MapGroup("/api/calls/{id}").RequireAuthorization();
        calls.MapPost("/accept", (ClaimsPrincipal user, string id, CallService c) => Reply(c.Accept(user.Me(), id)));
        calls.MapPost("/reject", (ClaimsPrincipal user, string id, CallService c) => Reply(c.Reject(user.Me(), id)));
        calls.MapPost("/cancel", (ClaimsPrincipal user, string id, CallService c) => Reply(c.Cancel(user.Me(), id)));
        calls.MapPost("/end", (ClaimsPrincipal user, string id, CallService c) => Reply(c.End(user.Me(), id)));
        calls.MapPost("/signal", (ClaimsPrincipal user, string id, SignalRequest body, CallService c) =>
            Reply(c.Signal(user.Me(), id, body.Payload)));
    }

    public static void MapGames(this IEndpointRouteBuilder app)
    {
        var matches = app.MapGroup("/api/matches/{id}").RequireAuthorization();
        matches.MapGet("/", (ClaimsPrincipal user, string id, MatchService m) => Reply(m.Get(user.Me(), id)));
        matches.MapPost("/move", (ClaimsPrincipal user, string id, MoveRequest v, MatchService m) =>
            Reply(m.Move(user.Me(), id, new(v.FromRow, v.FromCol), new(v.ToRow, v.ToCol))));
        matches.MapPost("/resign", (ClaimsPrincipal user, string id, MatchService m) => Reply(m.Resign(user.Me(), id)));
        matches.MapPost("/draw", (ClaimsPrincipal user, string id, MatchService m) => Reply(m.OfferDraw(user.Me(), id)));
        matches.MapPost("/draw/answer", (ClaimsPrincipal user, string id, AnswerRequest a, MatchService m) =>
            Reply(m.RespondDraw(user.Me(), id, a.Accept)));
        matches.MapPost("/save", (ClaimsPrincipal user, string id, MatchService m) => Reply(m.RequestSave(user.Me(), id)));
        matches.MapPost("/save/answer", (ClaimsPrincipal user, string id, AnswerRequest a, MatchService m) =>
            Reply(m.RespondSave(user.Me(), id, a.Accept)));

        // MC-83, MC-84.
        var saved = app.MapGroup("/api/games").RequireAuthorization();
        saved.MapGet("/", (ClaimsPrincipal user, MatchService m) => m.History(user.Me()));
        saved.MapGet("/{id}", (ClaimsPrincipal user, string id, MatchService m) => Reply(m.GetSaved(user.Me(), id)));
        saved.MapDelete("/{id}", (ClaimsPrincipal user, string id, MatchService m) => Reply(m.DeleteSaved(user.Me(), id)));
        saved.MapPost("/{id}/load", (ClaimsPrincipal user, string id, MatchService m) => Reply(m.RequestLoad(user.Me(), id)));
        saved.MapPost("/{id}/load/answer", (ClaimsPrincipal user, string id, AnswerRequest a, MatchService m) =>
            Reply(m.RespondLoad(user.Me(), id, a.Accept)));

        // MC-108, MC-132, MC-133, MC-134.
        var bot = app.MapGroup("/api/bot").RequireAuthorization();
        bot.MapPost("/games", (ClaimsPrincipal user, BotCreateRequest r, BotGameService s) =>
            Reply(s.Create(user.Me(), r.Level, r.PlayerColor, r.TimeMinutes, r.DiscardExisting)));
        bot.MapGet("/unfinished", (ClaimsPrincipal user, BotGameService s) =>
            s.Unfinished(user.Me()) is { } g ? Results.Ok(new { g.Id, g.Level, g.Status }) : Results.NoContent());
        bot.MapGet("/games/{id}", (ClaimsPrincipal user, string id, BotGameService s) => Reply(s.Get(user.Me(), id)));
        bot.MapPost("/games/{id}/move", (ClaimsPrincipal user, string id, MoveRequest v, BotGameService s) =>
            Reply(s.Move(user.Me(), id, new(v.FromRow, v.FromCol), new(v.ToRow, v.ToCol))));
        bot.MapPost("/games/{id}/pause", (ClaimsPrincipal user, string id, BotGameService s) => Reply(s.Pause(user.Me(), id)));
        bot.MapPost("/games/{id}/resume", (ClaimsPrincipal user, string id, BotGameService s) => Reply(s.Resume(user.Me(), id)));
        bot.MapPost("/games/{id}/resign", (ClaimsPrincipal user, string id, BotGameService s) => Reply(s.Resign(user.Me(), id)));
        bot.MapPost("/games/{id}/undo", (ClaimsPrincipal user, string id, BotGameService s) => Reply(s.Undo(user.Me(), id)));
        bot.MapPost("/games/{id}/hint", (ClaimsPrincipal user, string id, BotGameService s) => Reply(s.GetHint(user.Me(), id)));
        bot.MapGet("/stats", (ClaimsPrincipal user, BotGameService s) => s.Stats(user.Me()));
    }
}
