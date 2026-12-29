using System.Text;
using System.Text.RegularExpressions;

namespace CoTuong.Logic.Chat;

// MC-130: thay từ cấm bằng ***. Danh sách được đọc lại mỗi lần lọc nên sửa cấu hình là có hiệu lực.
public sealed class BannedWordFilter
{
    private readonly Func<IEnumerable<string>> _words;

    public BannedWordFilter(Func<IEnumerable<string>> words) => _words = words;

    public string Filter(string text)
    {
        var alternatives = _words()
            .Where(w => !string.IsNullOrWhiteSpace(w))
            .Select(w => w.Trim().Normalize(NormalizationForm.FormC))
            .OrderByDescending(w => w.Length) // cụm dài được so trước
            .Select(w => string.Join(@"\s+", w.Split(' ', StringSplitOptions.RemoveEmptyEntries).Select(Regex.Escape)))
            .ToList();
        if (alternatives.Count == 0) return text;

        // Không khớp khi từ cấm nằm trong một từ dài hơn (liền trước/sau là chữ, dấu hoặc số).
        var pattern = $@"(?<![\p{{L}}\p{{M}}\p{{N}}])(?:{string.Join('|', alternatives)})(?![\p{{L}}\p{{M}}\p{{N}}])";
        return Regex.Replace(text, pattern, "***", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);
    }
}
