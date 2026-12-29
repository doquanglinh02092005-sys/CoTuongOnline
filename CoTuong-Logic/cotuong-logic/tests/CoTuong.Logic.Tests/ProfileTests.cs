using CoTuong.Logic.Accounts;
using static CoTuong.Logic.Tests.TestRunner;

namespace CoTuong.Logic.Tests;

public static class ProfileTests
{
    private sealed class MemoryFiles : IAvatarStorage
    {
        public readonly Dictionary<string, byte[]> Files = new();
        public void Save(string fileName, byte[] content) => Files[fileName] = content;
        public void Delete(string fileName) => Files.Remove(fileName);
    }

    // PNG 1x1 hợp lệ.
    public static readonly byte[] Png = Convert.FromBase64String(
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==");
    private static readonly byte[] Jpeg =
        { 0xFF, 0xD8, 0xFF, 0xC0, 0, 4, 1, 1, 0xFF, 0xDA, 0, 2, 9, 9, 9, 0xFF, 0xD9 };
    private static readonly byte[] WebP =
        "RIFF"u8.ToArray().Concat(new byte[] { 14, 0, 0, 0 }).Concat("WEBPVP8 "u8.ToArray()).Concat(new byte[] { 2, 0, 0, 0, 0, 0 }).ToArray();

    private sealed record Setup(InMemoryAccountStore Accounts, MemoryFiles Files, AvatarService Avatars,
        ProfileService Profiles, RegistrationService Registration);

    private static Setup Make()
    {
        var accounts = new InMemoryAccountStore();
        var files = new MemoryFiles();
        var avatars = new AvatarService(accounts, files);
        var time = new FakeTime();
        return new Setup(accounts, files, avatars, new ProfileService(accounts, time),
            new RegistrationService(accounts, p => "hash:" + p.Length, avatars, time));
    }

    private static RegistrationRequest Request(string user = "nguoi_choi1", string email = "a@example.com") =>
        new(user, "Matkhau@123", "Matkhau@123", "Nguyễn Văn A", email, true);

    public static void Run(TestRunner t)
    {
        t.Test("MC-7: lưu mật khẩu đã băm, chưa kích hoạt, ảnh mặc định", () =>
        {
            var s = Make();
            var account = s.Accounts.Find(s.Registration.Register(Request()).AccountId!)!;
            Eq("hash:11", account.PasswordHash);
            Eq(false, account.IsActivated);
            Eq(AvatarService.DefaultUrl, AvatarService.Url(account));
        });

        t.Test("MC-7: trường không bắt buộc được lưu và kiểm tra", () =>
        {
            var s = Make();
            var ok = s.Registration.Register(Request() with { Phone = "0901 234 567", BirthDate = "2000-05-20", Gender = "Female" });
            var p = s.Profiles.Get(ok.AccountId!)!;
            Eq("0901234567", p.Phone);
            Eq("2000-05-20", p.BirthDate);
            Eq("female", p.Gender);
            var bad = s.Registration.Register(Request("khac_123", "b@example.com") with { Phone = "abc", BirthDate = "2999-01-01", Gender = "x" });
            Eq("BIRTHDATE_FUTURE,GENDER_INVALID,PHONE_INVALID", string.Join(",", bad.Errors.Select(e => e.Code).Order()));
        });

        t.Test("MC-7/MC-52: ảnh lúc đăng ký được nhận; ảnh sai thì không tạo tài khoản", () =>
        {
            var s = Make();
            var ok = s.Registration.Register(Request() with { AvatarBase64 = Convert.ToBase64String(Png) });
            True(s.Profiles.Get(ok.AccountId!)!.AvatarUrl.EndsWith(".png"));
            var bad = s.Registration.Register(Request("khac_123", "b@example.com") with { AvatarBase64 = "aGVsbG8=" });
            Eq("AVATAR_BAD_TYPE", bad.Errors.Single().Code);
            Eq(1, s.Accounts.Count);
        });

        t.Test("MC-66: nhận JPG, PNG, WebP theo nội dung; tên do server đặt", () =>
        {
            var s = Make();
            var id = s.Registration.Register(Request()).AccountId!;
            foreach (var (bytes, extension) in new[] { (Png, ".png"), (Jpeg, ".jpg"), (WebP, ".webp") })
            {
                var result = s.Avatars.Upload(id, bytes);
                True(result.Ok && result.Value!.EndsWith(extension), extension);
                Eq(1, s.Files.Files.Count, "ảnh cũ phải được xóa"); // ảnh mới thay ảnh cũ
            }
        });

        t.Test("MC-66: từ chối tệp giả đuôi, tệp cụt và tệp quá 2 MB", () =>
        {
            var s = Make();
            var id = s.Registration.Register(Request()).AccountId!;
            Eq("AVATAR_BAD_TYPE", s.Avatars.Upload(id, "<svg onload=alert(1)>"u8.ToArray()).Error!.Code);
            Eq("AVATAR_BAD_TYPE", s.Avatars.Upload(id, Png[..20]).Error!.Code);
            Eq("AVATAR_BAD_TYPE", s.Avatars.Upload(id, Png[..8].Concat(new byte[30]).ToArray()).Error!.Code);
            Eq("AVATAR_TOO_LARGE", s.Avatars.Upload(id, new byte[AvatarService.MaxBytes + 1]).Error!.Code);
            Eq(0, s.Files.Files.Count);
        });

        t.Test("MC-52/66: xóa ảnh thì về ảnh mặc định", () =>
        {
            var s = Make();
            var id = s.Registration.Register(Request()).AccountId!;
            s.Avatars.Upload(id, Png);
            Eq(AvatarService.DefaultUrl, s.Avatars.Remove(id).Value);
            Eq(AvatarService.DefaultUrl, s.Profiles.Get(id)!.AvatarUrl);
            Eq(0, s.Files.Files.Count);
        });

        t.Test("MC-65: cập nhật hồ sơ, không đổi được username/email", () =>
        {
            var s = Make();
            var id = s.Registration.Register(Request()).AccountId!;
            var result = s.Profiles.Update(id, new ProfileUpdate(" Trần B ", "+84901234567", "1999-01-02", "male"));
            True(result.Ok);
            Eq("Trần B", result.Profile!.FullName);
            Eq("nguoi_choi1", result.Profile.Username);
            Eq("a@example.com", result.Profile.Email);
        });

        t.Test("MC-65: họ tên trống, ngày sinh tương lai, SĐT sai thì không lưu gì", () =>
        {
            var s = Make();
            var id = s.Registration.Register(Request()).AccountId!;
            var result = s.Profiles.Update(id, new ProfileUpdate("  ", "12", "2999-01-01", null));
            Eq("BIRTHDATE_FUTURE,FULLNAME_REQUIRED,PHONE_INVALID", string.Join(",", result.Errors.Select(e => e.Code).Order()));
            Eq("Nguyễn Văn A", s.Profiles.Get(id)!.FullName);
        });
    }
}
