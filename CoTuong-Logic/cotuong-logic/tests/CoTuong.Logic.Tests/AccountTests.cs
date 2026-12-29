using System.Text.RegularExpressions;
using CoTuong.Logic.Accounts;
using static CoTuong.Logic.Tests.TestRunner;

namespace CoTuong.Logic.Tests;

public static class AccountTests
{
    private sealed class FakeMail : IEmailSender
    {
        public readonly List<(string To, string Subject, string Body)> Sent = new();
        public bool Fail;
        public async Task SendAsync(string to, string subject, string body, CancellationToken cancellationToken = default)
        {
            await Task.Delay(5, cancellationToken);
            if (Fail) throw new InvalidOperationException("SMTP lỗi");
            lock (Sent) Sent.Add((to, subject, body));
        }
        public string LastCode => Regex.Match(Sent[^1].Body, @"\b\d{6}\b").Value;
    }

    private static RegistrationRequest Valid(string user = "nguoi_choi1", string email = "a@example.com") =>
        new(user, "Matkhau@123", "Matkhau@123", "Nguyễn Văn A", email, true);

    private static (OtpService Otp, InMemoryAccountStore Accounts, FakeMail Mail, FakeTime Time, string Id) Setup()
    {
        var accounts = new InMemoryAccountStore();
        var id = new RegistrationService(accounts, p => "hash").Register(Valid()).AccountId!;
        var mail = new FakeMail();
        var time = new FakeTime();
        return (new OtpService(accounts, new InMemoryOtpStore(), mail, time), accounts, mail, time, id);
    }

    private static OtpResult Send(OtpService otp, string id) => otp.SendAsync(id, OtpPurpose.Activation).GetAwaiter().GetResult();
    private static OtpResult Check(OtpService otp, string id, string code) =>
        otp.VerifyAsync(id, OtpPurpose.Activation, code).GetAwaiter().GetResult();
    private static string WrongCode(string code) => code == "000000" ? "000001" : "000000";

    public static void Run(TestRunner t)
    {
        t.Test("MC-49 trả tất cả lỗi một lần", () =>
        {
            var service = new RegistrationService(new InMemoryAccountStore(), p => p);
            var result = service.Register(new("ab", "123", "456", "  ", "sai", false));
            True(!result.Ok);
            Eq("username,password,confirmPassword,email,fullName,acceptedTerms",
                string.Join(',', result.Errors.Select(e => e.Field)));
        });
        t.Test("MC-49 biên username, mật khẩu, email", () =>
        {
            var service = new RegistrationService(new InMemoryAccountStore(), p => p);
            bool Has(RegistrationRequest r, string field) => service.Register(r).Errors.Any(e => e.Field == field);
            foreach (var bad in new[] { "abcde", new string('a', 31), "abc def", "tên_đẹp", "abc-def" })
                True(Has(Valid(bad) with { AcceptedTerms = false }, "username"), $"username {bad}");
            foreach (var good in new[] { "abc_12", new string('a', 30) })
                True(!Has(Valid(good) with { AcceptedTerms = false }, "username"), $"username {good}");
            foreach (var bad in new[] { "Ab@1234", "abcd@1234", "ABCD@1234", "Abcd@efgh", "Abcd12345", "Abcd 12345", "Ab@1" + new string('x', 61) })
                True(Has(Valid() with { Password = bad, ConfirmPassword = bad, AcceptedTerms = false }, "password"), $"mật khẩu {bad}");
            foreach (var bad in new[] { "a@b", "a b@c.com", "a..b@c.com", ".a@c.com", "@c.com", "a@-c.com" })
                True(Has(Valid(email: bad) with { AcceptedTerms = false }, "email"), $"email {bad}");
        });
        t.Test("MC-49 báo đúng trường bị trùng", () =>
        {
            var service = new RegistrationService(new InMemoryAccountStore(), p => p);
            True(service.Register(Valid()).Ok);
            Eq("username", service.Register(Valid(email: "b@example.com")).Errors.Single().Field);
            Eq("email", service.Register(Valid("nguoi_choi2", "A@EXAMPLE.COM")).Errors.Single().Field);
            Eq(2, service.Register(Valid("NGUOI_CHOI1")).Errors.Count);
        });
        t.Test("MC-49 hai yêu cầu cùng tên đồng thời chỉ tạo một", () =>
        {
            var store = new InMemoryAccountStore();
            var service = new RegistrationService(store, p => p);
            var ok = 0;
            Parallel.For(0, 100, i => { if (service.Register(Valid(email: $"u{i}@example.com")).Ok) Interlocked.Increment(ref ok); });
            Eq(1, ok);
            Eq(1, store.Count);
        });
        t.Test("MC-50 email có tên game, mã 6 số, thời hạn; đúng mã thì kích hoạt", () =>
        {
            var (otp, accounts, mail, _, id) = Setup();
            True(Send(otp, id).Ok);
            var (to, subject, body) = mail.Sent.Single();
            Eq("a@example.com", to);
            True(subject.Contains("CoTuongOnline") && body.Contains("CoTuongOnline") && body.Contains("5 phút"), "nội dung email");
            Eq(6, mail.LastCode.Length);
            True(Check(otp, id, mail.LastCode).Ok);
            True(accounts.Find(id)!.IsActivated);
            Eq(OtpStatus.AlreadyActivated, Check(otp, id, mail.LastCode).Status);
        });
        t.Test("MC-50 gửi email lỗi", () =>
        {
            var (otp, accounts, mail, _, id) = Setup();
            mail.Fail = true;
            Eq(OtpStatus.SendFailed, Send(otp, id).Status);
            True(!accounts.Find(id)!.IsActivated);
            mail.Fail = false;
            True(Send(otp, id).Ok, "gửi lỗi không tính cooldown");
        });
        t.Test("MC-51 cooldown 60 giây và mã cũ mất hiệu lực", () =>
        {
            var (otp, _, mail, time, id) = Setup();
            Send(otp, id);
            var first = mail.LastCode;
            time.Advance(20);
            var early = Send(otp, id);
            Eq(OtpStatus.Cooldown, early.Status);
            Eq(40, early.RetryAfterSeconds);
            time.Advance(40);
            True(Send(otp, id).Ok);
            if (mail.LastCode != first) Eq(OtpStatus.Wrong, Check(otp, id, first).Status);
            True(Check(otp, id, mail.LastCode).Ok);
            Eq(OtpStatus.AlreadyActivated, Send(otp, id).Status);
        });
        t.Test("MC-51 gửi lại thất bại thì giữ mã cũ", () =>
        {
            var (otp, _, mail, time, id) = Setup();
            Send(otp, id);
            var first = mail.LastCode;
            time.Advance(60);
            mail.Fail = true;
            Eq(OtpStatus.SendFailed, Send(otp, id).Status);
            True(Check(otp, id, first).Ok);
        });
        t.Test("MC-51 hết hạn sau 5 phút", () =>
        {
            var (otp, _, mail, time, id) = Setup();
            Send(otp, id);
            time.Advance(299);
            Eq(OtpStatus.Wrong, Check(otp, id, WrongCode(mail.LastCode)).Status);
            time.Advance(1);
            Eq(OtpStatus.Expired, Check(otp, id, mail.LastCode).Status);
        });
        t.Test("MC-51 sai 5 lần thì khóa, mã mới có lại 5 lần", () =>
        {
            var (otp, _, mail, time, id) = Setup();
            Send(otp, id);
            for (var i = 4; i >= 1; i--) Eq(i, Check(otp, id, WrongCode(mail.LastCode)).AttemptsLeft);
            Eq(OtpStatus.Locked, Check(otp, id, WrongCode(mail.LastCode)).Status);
            Eq(OtpStatus.Locked, Check(otp, id, mail.LastCode).Status);
            time.Advance(60);
            True(Send(otp, id).Ok);
            Eq(4, Check(otp, id, WrongCode(mail.LastCode)).AttemptsLeft);
            True(Check(otp, id, mail.LastCode).Ok);
        });
        t.Test("MC-51 gửi đồng thời chỉ ra một email", () =>
        {
            var (otp, _, mail, _, id) = Setup();
            Task.WhenAll(Enumerable.Range(0, 20).Select(_ => otp.SendAsync(id, OtpPurpose.Activation))).GetAwaiter().GetResult();
            Eq(1, mail.Sent.Count);
        });
    }
}
