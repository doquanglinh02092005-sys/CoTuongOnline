using CoTuong.Logic.Common;

namespace CoTuong.Logic.Accounts;

public sealed record ProfileDto(string Username, string Email, string FullName, string? Phone,
    string? BirthDate, string? Gender, string AvatarUrl);

// Không có trường username và email: hai trường này không đổi được qua API hồ sơ (MC-65).
public sealed record ProfileUpdate(string? FullName, string? Phone, string? BirthDate, string? Gender);

public sealed record ProfileResult(ProfileDto? Profile, IReadOnlyList<FieldError> Errors)
{
    public bool Ok => Profile is not null;
}

// userId luôn lấy từ phiên đăng nhập, nên không xem hoặc sửa được hồ sơ người khác.
public sealed class ProfileService
{
    private readonly IAccountStore _accounts;
    private readonly TimeProvider _time;

    public ProfileService(IAccountStore accounts, TimeProvider? time = null)
    {
        _accounts = accounts;
        _time = time ?? TimeProvider.System;
    }

    public ProfileDto? Get(string userId) => _accounts.Find(userId) is { } a ? ToDto(a) : null;

    public ProfileResult Update(string userId, ProfileUpdate update)
    {
        var errors = new List<FieldError>();
        var fullName = update.FullName?.Trim() ?? "";
        ProfileRules.CheckFullName(fullName, errors);
        var optional = ProfileRules.CheckOptional(
            update.Phone, update.BirthDate, update.Gender, ProfileRules.Today(_time), errors);
        if (errors.Count > 0) return new ProfileResult(null, errors);

        var before = _accounts.Update(userId, a => a with
        {
            FullName = fullName, Phone = optional.Phone, BirthDate = optional.BirthDate, Gender = optional.Gender
        });
        if (before is null)
            return new ProfileResult(null, new[] { new FieldError("", "NOT_FOUND", "Không tìm thấy tài khoản") });
        return new ProfileResult(Get(userId), errors);
    }

    private static ProfileDto ToDto(Account a) => new(a.Username, a.Email, a.FullName, a.Phone,
        a.BirthDate?.ToString("yyyy-MM-dd"), a.Gender, AvatarService.Url(a));
}
