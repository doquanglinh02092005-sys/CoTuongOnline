using System.Text;
using System.Text.RegularExpressions;

namespace CoTuong.Logic.Chat;

// Làm sạch tin nhắn ở server (MC-129). FE vẫn phải hiển thị bằng textContent, không dùng innerHTML.
public static class ChatSanitizer
{
    public const int MaxLength = 500;
    public const int MaxRawLength = 4000; // chặn sớm dữ liệu quá lớn trước khi chạy regex

    // Chỉ coi là thẻ HTML khi sau '<' là chữ cái, '/' hoặc '!', nên "2 < 3" và "<3" được giữ nguyên.
    private static readonly Regex Html = new(
        @"<(script|style)\b[^<>]*>[\s\S]*?</\1\s*>|<!--[\s\S]*?-->|</?[a-zA-Z][^<>]*>|<![^<>]*>",
        RegexOptions.IgnoreCase | RegexOptions.Compiled);

    public static string Clean(string raw)
    {
        var text = StripCharacters(raw).Normalize(NormalizationForm.FormC);
        string previous;
        do { previous = text; text = Html.Replace(text, ""); } while (text != previous);
        return text.Trim();
    }

    public static int Length(string text) => text.EnumerateRunes().Count();

    private static string StripCharacters(string raw)
    {
        var result = new StringBuilder(raw.Length);
        // EnumerateRunes đổi surrogate lẻ thành U+FFFD nên Normalize không bị lỗi.
        foreach (var rune in raw.EnumerateRunes())
        {
            var c = rune.Value;
            if (c is '\r' or '\n' or '\t') { result.Append(' '); continue; }
            if (Rune.IsControl(rune) || (c & 0xFFFE) == 0xFFFE || c is >= 0xFDD0 and <= 0xFDEF) continue; // ký tự không hợp lệ làm Normalize lỗi
            // ký tự vô hình / đảo chiều chữ; giữ U+200D vì emoji ghép cần nó
            if (c is 0x200B or 0x200C or 0x2060 or 0xFEFF or (>= 0x202A and <= 0x202E) or (>= 0x2066 and <= 0x2069)) continue;
            result.Append(rune.ToString());
        }
        return result.ToString();
    }
}
