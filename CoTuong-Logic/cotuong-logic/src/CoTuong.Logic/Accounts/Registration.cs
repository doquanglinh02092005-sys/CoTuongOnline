using System.Text.RegularExpressions;

namespace CoTuong.Logic.Accounts;

public sealed record RegistrationRequest(
    string? Username, string? Password, string? ConfirmPassword, string? FullName, string? Email, bool AcceptedTerms,
    string? Phone = null, string? BirthDate = null, string? Gender = null, string? AvatarBase64 = null);

public sealed record FieldError(string Field, string Code, string Message);

public sealed record RegistrationResult(string? AccountId, IReadOnlyList<FieldError> Errors)
{
    public bool Ok => AccountId is not null;
}

// MC-49: kiểm tra lại toàn bộ ở server, trả tất cả lỗi trong một lần.
public sealed class RegistrationService
{
    private static readonly Regex UsernamePattern = new(@"^[A-Za-z0-9_]{6,30}\z");
    private static readonly Regex EmailPattern = new(
        @"^[A-Za-z0-9_%+\-]+(\.[A-Za-z0-9_%+\-]+)*@([A-Za-z0-9]([A-Za-z0-9\-]*[A-Za-z0-9])?\.)+[A-Za-z]{2,}\z");

    private readonly IAccountStore _store;
    private readonly Func<string, string> _hashPassword;
    private readonly AvatarService? _avatars;
    private readonly TimeProvider _time;

    // hashPassword: truyền hàm băm của dự án (MC-62), ví dụ PasswordHasher<T> của ASP.NET Core Identity.
    public RegistrationService(IAccountStore store, Func<string, string> hashPassword,
        AvatarService? avatars = null, TimeProvider? time = null)
    {
        _store = store;
        _hashPassword = hashPassword;
        _avatars = avatars;
        _time = time ?? TimeProvider.System;
    }

    public RegistrationResult Register(RegistrationRequest request)
    {
        var username = request.Username?.Trim() ?? "";
        var email = request.Email?.Trim() ?? "";
        var fullName = request.FullName?.Trim() ?? "";
        var password = request.Password ?? "";
        var errors = new List<FieldError>();
        void Add(string field, string code, string message) => errors.Add(new FieldError(field, code, message));

        if (!UsernamePattern.IsMatch(username))
            Add("username", "USERNAME_INVALID", "Tên đăng nhập 6–30 ký tự, chỉ gồm chữ không dấu, số và dấu gạch dưới");
        else if (_store.UsernameExists(username)) errors.Add(Duplicate("username"));

        if (!IsStrongPassword(password))
            Add("password", "PASSWORD_WEAK", "Mật khẩu 8–64 ký tự, có chữ hoa, chữ thường, chữ số và ký tự đặc biệt");
        if (password != (request.ConfirmPassword ?? ""))
            Add("confirmPassword", "PASSWORD_MISMATCH", "Mật khẩu xác nhận không khớp");

        if (email.Length > 254 || !EmailPattern.IsMatch(email))
            Add("email", "EMAIL_INVALID", "Email không đúng định dạng");
        else if (_store.EmailExists(email)) errors.Add(Duplicate("email"));

        ProfileRules.CheckFullName(fullName, errors);
        var optional = ProfileRules.CheckOptional(
            request.Phone, request.BirthDate, request.Gender, ProfileRules.Today(_time), errors);
        if (!request.AcceptedTerms) Add("acceptedTerms", "TERMS_REQUIRED", "Bạn cần đồng ý điều khoản");

        // Ảnh đại diện lúc đăng ký là tùy chọn; kiểm tra như khi tải lên (MC-66).
        byte[]? avatar = null;
        if (!string.IsNullOrEmpty(request.AvatarBase64))
        {
            var (bytes, error) = AvatarService.Decode(request.AvatarBase64);
            if (error is not null) errors.Add(error);
            else avatar = bytes;
        }

        if (errors.Count > 0) return new RegistrationResult(null, errors);

        // Hai yêu cầu đồng thời có thể cùng qua bước kiểm tra trên; TryCreate là chốt chặn cuối.
        var taken = _store.TryCreate(new NewAccount(username, _hashPassword(password), email, fullName,
            optional.Phone, optional.BirthDate, optional.Gender), out var id);
        if (id is not null && avatar is not null) _avatars?.Upload(id, avatar);
        return new RegistrationResult(id, taken.Select(Duplicate).ToList());
    }

    private static FieldError Duplicate(string field) => field == "username"
        ? new FieldError(field, "USERNAME_TAKEN", "Tên đăng nhập đã được dùng")
        : new FieldError(field, "EMAIL_TAKEN", "Email đã được dùng");

    private static bool IsStrongPassword(string p) =>
        p.Length is >= 8 and <= 64
        && p.Any(char.IsUpper) && p.Any(char.IsLower) && p.Any(char.IsDigit)
        && p.Any(c => !char.IsLetterOrDigit(c) && !char.IsWhiteSpace(c));
}
