using System.Security.Claims;
using System.Text.Encodings.Web;
using Microsoft.AspNetCore.Authentication;
using Microsoft.Extensions.Options;

namespace WebSample;

// CHỈ ĐỂ CHẠY THỬ: tin vào header X-Demo-User (hoặc ?access_token cho SignalR), ai cũng giả được người khác.
// Đăng nhập thật là MC-63/MC-62 (JWT) của nhóm. Program.cs chỉ bật lớp này ở môi trường Development.
public sealed class DemoAuthHandler(IOptionsMonitor<AuthenticationSchemeOptions> options, ILoggerFactory logger,
    UrlEncoder encoder) : AuthenticationHandler<AuthenticationSchemeOptions>(options, logger, encoder)
{
    public const string SchemeName = "Demo";

    protected override Task<AuthenticateResult> HandleAuthenticateAsync()
    {
        var user = Request.Headers["X-Demo-User"].FirstOrDefault();
        if (string.IsNullOrEmpty(user) && Request.Path.StartsWithSegments("/hubs"))
        {
            user = Request.Query["access_token"].FirstOrDefault();
            var bearer = Request.Headers.Authorization.FirstOrDefault();
            if (string.IsNullOrEmpty(user) && bearer?.StartsWith("Bearer ") == true) user = bearer[7..];
        }
        if (string.IsNullOrEmpty(user)) return Task.FromResult(AuthenticateResult.NoResult());

        var identity = new ClaimsIdentity(new[] { new Claim(ClaimTypes.NameIdentifier, user) }, SchemeName);
        return Task.FromResult(AuthenticateResult.Success(
            new AuthenticationTicket(new ClaimsPrincipal(identity), SchemeName)));
    }
}
