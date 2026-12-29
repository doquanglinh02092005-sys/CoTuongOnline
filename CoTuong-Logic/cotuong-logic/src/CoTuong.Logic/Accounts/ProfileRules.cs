using System.Globalization;
using System.Text.RegularExpressions;

namespace CoTuong.Logic.Accounts;

// Quy tắc dùng chung cho đăng ký (MC-7) và cập nhật hồ sơ (MC-65).
public static class ProfileRules
{
    public const int MaxFullNameLength = 100;
    private static readonly Regex PhonePattern = new(@"^\+?[0-9]{9,15}\z");
    private static readonly string[] Genders = { "male", "female", "other" };

    public static void CheckFullName(string fullName, List<FieldError> errors)
    {
        if (fullName.Length == 0)
            errors.Add(new("fullName", "FULLNAME_REQUIRED", "Họ tên không được để trống"));
        else if (fullName.Length > MaxFullNameLength)
            errors.Add(new("fullName", "FULLNAME_TOO_LONG", "Họ tên tối đa 100 ký tự"));
    }

    // Trường không bắt buộc: để trống thì là null.
    public static (string? Phone, DateOnly? BirthDate, string? Gender) CheckOptional(
        string? phone, string? birthDate, string? gender, DateOnly today, List<FieldError> errors)
    {
        string? cleanPhone = null;
        if (!string.IsNullOrWhiteSpace(phone))
        {
            cleanPhone = phone.Trim().Replace(" ", "").Replace(".", "").Replace("-", "");
            if (!PhonePattern.IsMatch(cleanPhone))
                errors.Add(new("phone", "PHONE_INVALID", "Số điện thoại gồm 9–15 chữ số, có thể bắt đầu bằng +"));
        }

        DateOnly? date = null;
        if (!string.IsNullOrWhiteSpace(birthDate))
        {
            if (!DateOnly.TryParseExact(birthDate.Trim(), "yyyy-MM-dd", CultureInfo.InvariantCulture,
                    DateTimeStyles.None, out var parsed) || parsed.Year < 1900)
                errors.Add(new("birthDate", "BIRTHDATE_INVALID", "Ngày sinh không hợp lệ"));
            else if (parsed > today)
                errors.Add(new("birthDate", "BIRTHDATE_FUTURE", "Ngày sinh không được ở tương lai"));
            else date = parsed;
        }

        string? cleanGender = null;
        if (!string.IsNullOrWhiteSpace(gender))
        {
            cleanGender = gender.Trim().ToLowerInvariant();
            if (!Genders.Contains(cleanGender))
                errors.Add(new("gender", "GENDER_INVALID", "Giới tính không hợp lệ"));
        }
        return (cleanPhone, date, cleanGender);
    }

    // "Hôm nay" theo giờ Việt Nam (UTC+7).
    public static DateOnly Today(TimeProvider time) =>
        DateOnly.FromDateTime(time.GetUtcNow().ToOffset(TimeSpan.FromHours(7)).DateTime);
}
