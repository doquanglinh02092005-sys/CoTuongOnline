using System.Collections.Concurrent;
using System.Globalization;
using System.Security.Cryptography;
using System.Text;

namespace CoTuong.Logic.Accounts;

public enum OtpPurpose { Activation, PasswordReset }

public sealed record OtpRecord(byte[] CodeHash, DateTimeOffset SentAt, DateTimeOffset ExpiresAt, int FailedAttempts);

// Cài bằng database/Redis của dự án. Chỉ lưu bản băm của mã.
public interface IOtpStore
{
    OtpRecord? Get(string accountId, OtpPurpose purpose);
    void Save(string accountId, OtpPurpose purpose, OtpRecord record);
    void Delete(string accountId, OtpPurpose purpose);
}

public sealed class InMemoryOtpStore : IOtpStore
{
    private readonly ConcurrentDictionary<(string, OtpPurpose), OtpRecord> _records = new();

    public OtpRecord? Get(string accountId, OtpPurpose purpose) => _records.GetValueOrDefault((accountId, purpose));
    public void Save(string accountId, OtpPurpose purpose, OtpRecord record) => _records[(accountId, purpose)] = record;
    public void Delete(string accountId, OtpPurpose purpose) => _records.TryRemove((accountId, purpose), out _);
}

public enum OtpStatus { Ok, AccountNotFound, AlreadyActivated, Cooldown, SendFailed, NoCode, Wrong, Expired, Locked }

public sealed record OtpResult(OtpStatus Status, string Message, int RetryAfterSeconds = 0, int AttemptsLeft = 0)
{
    public bool Ok => Status == OtpStatus.Ok;
}

// MC-50 (gửi mã), MC-51 (gửi lại), 5 lần nhập / 5 phút theo MC-8.
// Đăng ký là singleton. Khóa trong bộ nhớ chỉ đủ khi chạy 1 instance server.
public sealed class OtpService
{
    public static readonly TimeSpan Lifetime = TimeSpan.FromMinutes(5);
    public static readonly TimeSpan Cooldown = TimeSpan.FromSeconds(60);
    public const int MaxAttempts = 5;

    private readonly IAccountStore _accounts;
    private readonly IOtpStore _store;
    private readonly IEmailSender _email;
    private readonly TimeProvider _time;
    private readonly string _gameName;
    private readonly ConcurrentDictionary<(string, OtpPurpose), SemaphoreSlim> _locks = new();

    public OtpService(IAccountStore accounts, IOtpStore store, IEmailSender email,
        TimeProvider? time = null, string gameName = "CoTuongOnline")
    {
        _accounts = accounts;
        _store = store;
        _email = email;
        _time = time ?? TimeProvider.System;
        _gameName = gameName;
    }

    // Dùng cho cả lần gửi đầu và "Gửi lại mã".
    public async Task<OtpResult> SendAsync(string accountId, OtpPurpose purpose, CancellationToken cancellationToken = default)
    {
        var gate = Gate(accountId, purpose);
        await gate.WaitAsync(cancellationToken);
        try
        {
            if (_accounts.Find(accountId) is not { } account) return NotFound();
            if (purpose == OtpPurpose.Activation && account.IsActivated) return Activated();

            var now = _time.GetUtcNow();
            if (_store.Get(accountId, purpose) is { } old && now - old.SentAt < Cooldown)
            {
                var wait = (int)Math.Ceiling((Cooldown - (now - old.SentAt)).TotalSeconds);
                return new OtpResult(OtpStatus.Cooldown, $"Vui lòng đợi {wait} giây rồi gửi lại", RetryAfterSeconds: wait);
            }

            var code = RandomNumberGenerator.GetInt32(0, 1_000_000).ToString("D6", CultureInfo.InvariantCulture);
            try
            {
                await _email.SendAsync(account.Email, $"{_gameName} - Mã xác thực",
                    $"Mã OTP của bạn cho {_gameName} là {code}. Mã có hiệu lực trong 5 phút.", cancellationToken);
            }
            catch (Exception ex) when (ex is not OperationCanceledException)
            {
                // Không lưu mã mới; tài khoản giữ nguyên trạng thái chưa kích hoạt.
                return new OtpResult(OtpStatus.SendFailed, "Không gửi được email, vui lòng thử lại");
            }

            var sentAt = _time.GetUtcNow();
            _store.Save(accountId, purpose, new OtpRecord(Hash(accountId, purpose, code), sentAt, sentAt + Lifetime, 0));
            return new OtpResult(OtpStatus.Ok, "Đã gửi mã OTP", AttemptsLeft: MaxAttempts);
        }
        finally { gate.Release(); }
    }

    public async Task<OtpResult> VerifyAsync(string accountId, OtpPurpose purpose, string? code,
        CancellationToken cancellationToken = default)
    {
        var gate = Gate(accountId, purpose);
        await gate.WaitAsync(cancellationToken);
        try
        {
            if (_accounts.Find(accountId) is not { } account) return NotFound();
            if (purpose == OtpPurpose.Activation && account.IsActivated) return Activated();
            if (_store.Get(accountId, purpose) is not { } record)
                return new OtpResult(OtpStatus.NoCode, "Chưa có mã, hãy yêu cầu gửi mã");
            if (record.FailedAttempts >= MaxAttempts) return Locked();
            if (_time.GetUtcNow() >= record.ExpiresAt)
                return new OtpResult(OtpStatus.Expired, "Mã đã hết hạn, hãy yêu cầu mã mới");

            if (!CryptographicOperations.FixedTimeEquals(record.CodeHash, Hash(accountId, purpose, code ?? "")))
            {
                record = record with { FailedAttempts = record.FailedAttempts + 1 };
                _store.Save(accountId, purpose, record);
                var left = MaxAttempts - record.FailedAttempts;
                return left == 0 ? Locked() : new OtpResult(OtpStatus.Wrong, $"Mã không đúng, còn {left} lần", AttemptsLeft: left);
            }

            if (purpose == OtpPurpose.Activation) _accounts.Activate(accountId);
            _store.Delete(accountId, purpose); // mã chỉ dùng một lần
            return new OtpResult(OtpStatus.Ok, "Xác thực thành công");
        }
        finally { gate.Release(); }
    }

    private SemaphoreSlim Gate(string accountId, OtpPurpose purpose) =>
        _locks.GetOrAdd((accountId, purpose), _ => new SemaphoreSlim(1, 1));

    private static byte[] Hash(string accountId, OtpPurpose purpose, string code) =>
        SHA256.HashData(Encoding.UTF8.GetBytes($"{accountId}|{purpose}|{code}"));

    private static OtpResult NotFound() => new(OtpStatus.AccountNotFound, "Không tìm thấy tài khoản");
    private static OtpResult Activated() => new(OtpStatus.AlreadyActivated, "Tài khoản đã được kích hoạt");
    private static OtpResult Locked() => new(OtpStatus.Locked, "Nhập sai quá 5 lần, hãy yêu cầu mã mới");
}
