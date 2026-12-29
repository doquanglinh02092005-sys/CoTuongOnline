using CoTuong.Logic.Chat;
using static CoTuong.Logic.Tests.TestRunner;

namespace CoTuong.Logic.Tests;

public static class ChatTests
{
    private sealed class Rooms : IRoomChatPolicy
    {
        public bool Enabled = true;
        public bool IsMember(string roomId, string userId) => userId != "nguoi-ngoai";
        public bool IsChatEnabled(string roomId) => Enabled;
    }

    private static ChatService Service(FakeTime time, Rooms? rooms = null, List<string>? banned = null) =>
        new(rooms ?? new Rooms(), new RateLimiter(time), new BannedWordFilter(() => banned ?? new() { "ngu", "đồ ngốc" }));

    private static ChatResult Send(string? text) => Service(new FakeTime()).Process("r", "u", text);

    public static void Run(TestRunner t)
    {
        t.Test("MC-129 độ dài và khoảng trắng", () =>
        {
            Eq(ChatError.Empty, Send(null).Error);
            Eq(ChatError.Empty, Send("   \n\t ").Error);
            Eq(ChatError.Empty, Send("<b></b>").Error);
            Eq(ChatError.None, Send("a").Error);
            Eq(ChatError.None, Send(new string('a', 500)).Error);
            Eq(ChatError.TooLong, Send(new string('a', 501)).Error);
            Eq(ChatError.None, Send(string.Concat(Enumerable.Repeat("😀", 500))).Error);
            Eq(ChatError.TooLong, Send(new string('a', 5000)).Error);
        });
        t.Test("MC-129 bỏ HTML và ký tự điều khiển, giữ chữ thường", () =>
        {
            Eq("chào bạn", Send("<b>chào</b>\u0000 bạn\u0007").Text);
            Eq("hi", Send("<script>alert(1)</script>hi").Text);
            Eq("hi", Send("<<b>img src=x onerror=alert(1)>hi").Text);
            Eq("2 < 3 > 1 <3", Send("2 < 3 > 1 <3").Text);
            Eq("a & b", Send("a & b").Text);
            Eq("👨\u200D👩\u200D👧", Send("👨\u200D👩\u200D👧").Text);
            Eq("ab", Send("a\uD800\u200Bb").Text!.Replace("\uFFFD", ""));
        });
        t.Test("MC-129 ký tự Unicode không hợp lệ không làm lỗi server", () =>
        {
            Eq("ab", Send("a\uFFFE\uFFFFb").Text);
            Eq(ChatError.None, Send("x\uDC00").Error);
        });
        t.Test("MC-129 quá 5 tin trong 5 giây", () =>
        {
            var time = new FakeTime();
            var chat = Service(time);
            for (var i = 0; i < 5; i++) { True(chat.Process("r", "u", "😀").Ok, $"tin {i + 1}"); time.Advance(0.5); }
            var sixth = chat.Process("r", "u", "6");
            Eq(ChatError.RateLimited, sixth.Error);
            Eq("Bạn gửi nhanh quá, đợi chút nhé", sixth.Message);
            True(chat.Process("r", "khac", "hi").Ok, "người khác không bị ảnh hưởng");
            True(chat.Process("r2", "u", "hi").Error == ChatError.RateLimited, "đổi phòng vẫn tính theo người");
            time.Advance(2.5); // đủ 5 giây kể từ tin đầu
            True(chat.Process("r", "u", "7").Ok, "hết cửa sổ");
            Eq(ChatError.RateLimited, chat.Process("r", "u", "8").Error);
        });
        t.Test("MC-129 giới hạn đúng khi gửi đồng thời", () =>
        {
            var limiter = new RateLimiter(new FakeTime());
            var accepted = 0;
            Parallel.For(0, 200, _ => { if (limiter.TryAcquire("u")) Interlocked.Increment(ref accepted); });
            Eq(5, accepted);
        });
        t.Test("MC-130 thay từ cấm, không khớp trong từ dài hơn", () =>
        {
            Eq("*** quá", Send("Ngu quá").Text);
            Eq("***, ***!", Send("NGU, ngu!").Text);
            Eq("bạn là *** à", Send("bạn là đồ   ngốc à").Text);
            Eq("*** quá", Send("ĐỒ NGỐC quá").Text);
            Eq("ngủ ngon, nguyên nhân, ngu1", Send("ngủ ngon, nguyên nhân, ngu1").Text);
            Eq("***", Send("n\u200Bgu").Text);
            Eq("***", Send("đồ ngốc".Normalize(System.Text.NormalizationForm.FormD)).Text);
        });
        t.Test("MC-130 đổi danh sách không cần build lại", () =>
        {
            var banned = new List<string>();
            var chat = Service(new FakeTime(), banned: banned);
            Eq("xyz", chat.Process("r", "u", "xyz").Text);
            banned.Add("xyz");
            Eq("***", chat.Process("r", "u", "xyz").Text);
        });
        t.Test("MC-130 người ngoài phòng / phòng tắt chat", () =>
        {
            var rooms = new Rooms();
            var chat = Service(new FakeTime(), rooms);
            Eq(ChatError.NotInRoom, chat.Process("r", "nguoi-ngoai", "hi").Error);
            rooms.Enabled = false;
            Eq(ChatError.ChatDisabled, chat.Process("r", "u", "hi").Error);
        });
    }
}
