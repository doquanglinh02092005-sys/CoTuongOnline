namespace CoTuong.Logic.Accounts;

public sealed record NewAccount(string Username, string PasswordHash, string Email, string FullName,
    string? Phone = null, DateOnly? BirthDate = null, string? Gender = null, string? AvatarFile = null);

// PasswordHash không bao giờ được trả ra API. AvatarFile = null nghĩa là dùng ảnh mặc định (MC-52).
public sealed record Account(string Id, string Username, string Email, bool IsActivated)
{
    public string PasswordHash { get; init; } = "";
    public string FullName { get; init; } = "";
    public string? Phone { get; init; }
    public DateOnly? BirthDate { get; init; }
    public string? Gender { get; init; }
    public string? AvatarFile { get; init; }
}

// Cài bằng database của dự án. TryCreate PHẢI nguyên tử: đặt UNIQUE INDEX cho username và email,
// bắt lỗi trùng khóa rồi trả về tên trường bị trùng (MC-49).
public interface IAccountStore
{
    bool UsernameExists(string username);
    bool EmailExists(string email);
    IReadOnlyList<string> TryCreate(NewAccount account, out string? accountId);
    Account? Find(string accountId);
    Account? FindByEmail(string email);
    void Activate(string accountId);
    // Sửa nguyên tử; trả về bản TRƯỚC khi sửa, null nếu không có tài khoản.
    Account? Update(string accountId, Func<Account, Account> change);
}

// Chỉ dùng cho kiểm thử / chạy thử.
public sealed class InMemoryAccountStore : IAccountStore
{
    private readonly object _sync = new();
    private readonly Dictionary<string, Account> _accounts = new();

    public int Count { get { lock (_sync) return _accounts.Count; } }

    public bool UsernameExists(string username)
    {
        lock (_sync) return _accounts.Values.Any(a => a.Username.Equals(username, StringComparison.OrdinalIgnoreCase));
    }

    public bool EmailExists(string email)
    {
        lock (_sync) return _accounts.Values.Any(a => a.Email.Equals(email, StringComparison.OrdinalIgnoreCase));
    }

    public IReadOnlyList<string> TryCreate(NewAccount account, out string? accountId)
    {
        lock (_sync)
        {
            var taken = new List<string>();
            if (UsernameExists(account.Username)) taken.Add("username");
            if (EmailExists(account.Email)) taken.Add("email");
            accountId = null;
            if (taken.Count > 0) return taken;
            accountId = Guid.NewGuid().ToString("N");
            _accounts[accountId] = new Account(accountId, account.Username, account.Email, false)
            {
                PasswordHash = account.PasswordHash, FullName = account.FullName, Phone = account.Phone,
                BirthDate = account.BirthDate, Gender = account.Gender, AvatarFile = account.AvatarFile
            };
            return taken;
        }
    }

    public Account? Find(string accountId)
    {
        lock (_sync) return _accounts.GetValueOrDefault(accountId);
    }

    public Account? FindByEmail(string email)
    {
        lock (_sync) return _accounts.Values.FirstOrDefault(a => a.Email.Equals(email, StringComparison.OrdinalIgnoreCase));
    }

    public Account? Update(string accountId, Func<Account, Account> change)
    {
        lock (_sync)
        {
            if (!_accounts.TryGetValue(accountId, out var before)) return null;
            _accounts[accountId] = change(before);
            return before;
        }
    }

    public void Activate(string accountId)
    {
        lock (_sync) _accounts[accountId] = _accounts[accountId] with { IsActivated = true };
    }
}
