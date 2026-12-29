using System.Buffers.Binary;
using CoTuong.Logic.Common;

namespace CoTuong.Logic.Accounts;

public enum ImageKind { Png, Jpeg, WebP }

// Kiểm tra nội dung tệp (chữ ký và cấu trúc khung), không tin phần đuôi tên (MC-66).
public static class ImageInspector
{
    public static ImageKind? Detect(ReadOnlySpan<byte> data) =>
        IsPng(data) ? ImageKind.Png : IsJpeg(data) ? ImageKind.Jpeg : IsWebP(data) ? ImageKind.WebP : null;

    private static bool IsPng(ReadOnlySpan<byte> d)
    {
        ReadOnlySpan<byte> signature = new byte[] { 137, 80, 78, 71, 13, 10, 26, 10 };
        if (d.Length < 8 || !d[..8].SequenceEqual(signature)) return false;
        var offset = 8;
        var sawData = false;
        for (var index = 0; offset + 12 <= d.Length; index++)
        {
            var length = BinaryPrimitives.ReadUInt32BigEndian(d[offset..]);
            if (length > d.Length - offset - 12) return false;
            var type = d.Slice(offset + 4, 4);
            if (index == 0)
            {
                if (!type.SequenceEqual("IHDR"u8) || length != 13) return false;
                if (BinaryPrimitives.ReadUInt32BigEndian(d[(offset + 8)..]) == 0
                    || BinaryPrimitives.ReadUInt32BigEndian(d[(offset + 12)..]) == 0) return false;
            }
            if (type.SequenceEqual("IDAT"u8)) sawData = true;
            offset += 12 + (int)length;
            if (type.SequenceEqual("IEND"u8)) return sawData && offset == d.Length;
        }
        return false;
    }

    private static bool IsJpeg(ReadOnlySpan<byte> d)
    {
        if (d.Length < 12 || d[0] != 0xFF || d[1] != 0xD8) return false;
        var offset = 2;
        var sawFrame = false;
        while (offset + 4 <= d.Length)
        {
            if (d[offset] != 0xFF) return false;
            var marker = d[offset + 1];
            if (marker == 0xFF) { offset++; continue; } // byte đệm
            var length = BinaryPrimitives.ReadUInt16BigEndian(d[(offset + 2)..]);
            if (length < 2 || offset + 2 + length > d.Length) return false;
            if (marker is >= 0xC0 and <= 0xCF and not (0xC4 or 0xC8 or 0xCC)) sawFrame = true;
            offset += 2 + length;
            if (marker == 0xDA) // bắt đầu dữ liệu ảnh: phải có dấu kết thúc FF D9 phía sau
                return sawFrame && d[offset..].LastIndexOf(new byte[] { 0xFF, 0xD9 }) >= 0;
        }
        return false;
    }

    private static bool IsWebP(ReadOnlySpan<byte> d)
    {
        if (d.Length < 20 || !d[..4].SequenceEqual("RIFF"u8) || !d.Slice(8, 4).SequenceEqual("WEBP"u8)) return false;
        if (BinaryPrimitives.ReadUInt32LittleEndian(d[4..]) != (uint)(d.Length - 8)) return false;
        var chunk = d.Slice(12, 4);
        return chunk.SequenceEqual("VP8 "u8) || chunk.SequenceEqual("VP8L"u8) || chunk.SequenceEqual("VP8X"u8);
    }
}

public interface IAvatarStorage
{
    void Save(string fileName, byte[] content);
    void Delete(string fileName);
}

public sealed class FileAvatarStorage : IAvatarStorage
{
    private readonly string _directory;

    public FileAvatarStorage(string directory)
    {
        _directory = directory;
        Directory.CreateDirectory(directory);
    }

    public void Save(string fileName, byte[] content) => File.WriteAllBytes(Path.Combine(_directory, fileName), content);
    public void Delete(string fileName) => File.Delete(Path.Combine(_directory, fileName));
}

// MC-52, MC-66. userId luôn lấy từ phiên đăng nhập nên chỉ đổi được ảnh của chính mình.
public sealed class AvatarService
{
    public const int MaxBytes = 2 * 1024 * 1024;
    public const string DefaultUrl = "/avatars/default.svg";

    private readonly IAccountStore _accounts;
    private readonly IAvatarStorage _storage;

    public AvatarService(IAccountStore accounts, IAvatarStorage storage)
    {
        _accounts = accounts;
        _storage = storage;
    }

    // Mọi nơi hiển thị ảnh đại diện đều lấy đường dẫn qua hàm này nên không bao giờ bị ảnh vỡ.
    public static string Url(Account? account) =>
        account?.AvatarFile is { } file ? $"/avatars/{file}" : DefaultUrl;

    public static (byte[]? Bytes, FieldError? Error) Decode(string base64)
    {
        if (base64.Length > MaxBytes / 3 * 4 + 8) return (null, TooLarge());
        byte[] bytes;
        try { bytes = Convert.FromBase64String(base64); }
        catch (FormatException) { return (null, BadType()); }
        if (bytes.Length > MaxBytes) return (null, TooLarge());
        return ImageInspector.Detect(bytes) is null ? (null, BadType()) : (bytes, null);
    }

    public Outcome<string> Upload(string userId, byte[] content)
    {
        if (content.Length > MaxBytes) return Fail(TooLarge());
        if (ImageInspector.Detect(content) is not { } kind) return Fail(BadType());
        if (_accounts.Find(userId) is null) return Outcome.Fail<string>("NOT_FOUND", "Không tìm thấy tài khoản");

        var extension = kind switch { ImageKind.Png => "png", ImageKind.Jpeg => "jpg", _ => "webp" };
        var fileName = $"{Guid.NewGuid():N}.{extension}"; // tên do server đặt
        _storage.Save(fileName, content);
        var before = _accounts.Update(userId, a => a with { AvatarFile = fileName });
        if (before?.AvatarFile is { } old) _storage.Delete(old);
        return Outcome.Success($"/avatars/{fileName}");
    }

    public Outcome<string> Remove(string userId)
    {
        var before = _accounts.Update(userId, a => a with { AvatarFile = null });
        if (before is null) return Outcome.Fail<string>("NOT_FOUND", "Không tìm thấy tài khoản");
        if (before.AvatarFile is { } old) _storage.Delete(old);
        return Outcome.Success(DefaultUrl);
    }

    private static Outcome<string> Fail(FieldError e) => Outcome.Fail<string>(e.Code, e.Message, e.Field);
    private static FieldError TooLarge() => new("avatar", "AVATAR_TOO_LARGE", "Ảnh tối đa 2 MB");
    private static FieldError BadType() => new("avatar", "AVATAR_BAD_TYPE", "Chỉ nhận ảnh JPG, PNG hoặc WebP");
}
