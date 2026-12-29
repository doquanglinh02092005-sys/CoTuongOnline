namespace CoTuong.Logic.Common;

// Mã lỗi để FE phân biệt trường hợp; Message là câu hiển thị cho người chơi.
public sealed record Error(string Code, string Message, string? Field = null);

public sealed record Outcome<T>(T? Value, Error? Error)
{
    public bool Ok => Error is null;
}

public static class Outcome
{
    public static Outcome<T> Success<T>(T value) => new(value, null);
    public static Outcome<T> Fail<T>(string code, string message, string? field = null) =>
        new(default, new Error(code, message, field));
}
