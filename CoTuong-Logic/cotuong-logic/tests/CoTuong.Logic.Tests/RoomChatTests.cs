using CoTuong.Logic.Chat;
using static CoTuong.Logic.Tests.TestRunner;

namespace CoTuong.Logic.Tests;

public static class RoomChatTests
{
    public static void Run(TestRunner t)
    {
        t.Test("MC-103: từ chối người ngoài phòng và phòng tắt chat", () =>
        {
            var w = new World();
            var code = w.FullRoom();
            Eq("NOT_IN_ROOM", w.Chat.Send("chi", code, "chào").Error!.Code);
            var off = w.FullRoom(a: "dung", b: "em", text: false);
            Eq("CHAT_DISABLED", w.Chat.Send("dung", off, "chào").Error!.Code);
            Eq(0, w.Messages.Latest(off, null, 100).Count);
        });

        t.Test("MC-103: 1–500 ký tự; hai máy nhận cùng tin theo đúng thứ tự; bỏ HTML", () =>
        {
            var w = new World();
            var code = w.FullRoom();
            Eq("EMPTY", w.Chat.Send("an", code, "   ").Error!.Code);
            Eq("TOO_LONG", w.Chat.Send("an", code, new string('a', 501)).Error!.Code);
            w.Chat.Send("an", code, "<b>một</b>");
            w.Chat.Send("binh", code, "hai tucam");
            var sent = w.Events.Events.Where(e => e.Event == "ChatMessage").ToList();
            Eq("một|hai ***", string.Join("|", sent.Select(e => ((ChatMessageView)e.Data).Text)));
            True(sent.All(e => e.To.Order().SequenceEqual(new[] { "an", "binh" })));
            Eq("Tên an", ((ChatMessageView)sent[0].Data).SenderName);
        });

        t.Test("MC-103: gửi đồng thời vẫn cùng thứ tự lưu và phát", () =>
        {
            var w = new World();
            var code = w.FullRoom();
            Parallel.For(0, 10, i => w.Chat.Send(i % 2 == 0 ? "an" : "binh", code, "tin " + i));
            var sent = w.Events.Events.Where(e => e.Event == "ChatMessage").Select(e => ((ChatMessageView)e.Data).Id);
            True(sent.SequenceEqual(w.Messages.Latest(code, null, 100).Select(m => m.Id)));
        });

        t.Test("MC-128: 100 tin mới nhất, cuộn lên thêm 50; chỉ thành viên", () =>
        {
            var w = new World();
            var code = w.FullRoom();
            for (var i = 1; i <= 180; i++)
            {
                w.Time.Advance(2);
                True(w.Chat.Send("an", code, "tin " + i).Ok);
            }
            var latest = w.Chat.History("binh", code).Value!;
            Eq(100, latest.Count);
            Eq("tin 81", latest[0].Text);
            Eq("tin 180", latest[^1].Text);
            var older = w.Chat.History("binh", code, latest[0].Id).Value!;
            Eq(50, older.Count);
            Eq("tin 31", older[0].Text);
            Eq("NOT_IN_ROOM", w.Chat.History("chi", code).Error!.Code);
        });

        t.Test("MC-131: chỉ người gửi thu hồi trong 5 phút; hai máy đều thấy", () =>
        {
            var w = new World();
            var code = w.FullRoom();
            var first = w.Chat.Send("an", code, "nhầm rồi").Value!;
            var second = w.Chat.Send("an", code, "tin hai").Value!;
            Eq("NOT_YOUR_MESSAGE", w.Chat.Recall("binh", code, first.Id).Error!.Code);
            Eq("MESSAGE_NOT_FOUND", w.Chat.Recall("an", code, 999).Error!.Code);
            w.Time.Advance(300);
            True(w.Chat.Recall("an", code, first.Id).Ok);
            Eq(1, w.Events.Count("ChatRecalled", "binh"));
            Eq(1, w.Events.Count("ChatRecalled", "an"));
            w.Time.Advance(1);
            Eq("RECALL_EXPIRED", w.Chat.Recall("an", code, second.Id).Error!.Code);
            var history = w.Chat.History("binh", code).Value!; // tải lại trang
            Eq(RoomChatService.RecalledText, history[0].Text);
            Eq(true, history[0].Recalled);
            True(!history.Any(m => m.Text.Contains("nhầm")));
        });
    }
}
