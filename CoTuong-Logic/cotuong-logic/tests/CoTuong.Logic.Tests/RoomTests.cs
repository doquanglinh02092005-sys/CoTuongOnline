using CoTuong.Logic.Chess;
using CoTuong.Logic.Rooms;
using static CoTuong.Logic.Tests.TestRunner;

namespace CoTuong.Logic.Tests;

public static class RoomTests
{
    public static void Run(TestRunner t)
    {
        t.Test("MC-34: kiểm tra tên, mật khẩu, thời gian", () =>
        {
            var w = new World();
            Eq("NAME_LENGTH", w.Rooms.Create("an", World.Request("abcd")).Error!.Code);
            Eq("NAME_LENGTH", w.Rooms.Create("an", World.Request(new string('a', 51))).Error!.Code);
            Eq("PASSWORD_LENGTH", w.Rooms.Create("an", World.Request(type: RoomType.Private, password: "123")).Error!.Code);
            Eq("PASSWORD_LENGTH", w.Rooms.Create("an", World.Request(type: RoomType.Private)).Error!.Code);
            Eq("TIME_INVALID", w.Rooms.Create("an", World.Request(minutes: 7)).Error!.Code);
            foreach (var (minutes, i) in new int?[] { 5, 10, 15, 30, null }.Select((m, i) => (m, i)))
                True(w.Rooms.Create("u" + i, World.Request(minutes: minutes)).Ok, $"thời gian {minutes}");
        });

        t.Test("MC-34: chủ phòng là thành viên đầu tiên, đang ở phòng khác thì không tạo được", () =>
        {
            var w = new World();
            var room = w.Rooms.Create("an", World.Request()).Value!;
            Eq("an", room.OwnerId);
            Eq("an", room.Members.Single().UserId);
            Eq("ALREADY_IN_ROOM", w.Rooms.Create("an", World.Request()).Error!.Code);
        });

        t.Test("MC-34: trùng mã thì sinh mã khác", () =>
        {
            var codes = new Queue<string>(new[] { "AAAAAA", "AAAAAA", "BBBBBB" });
            var w = new World(codes.Dequeue);
            Eq("AAAAAA", w.Rooms.Create("an", World.Request()).Value!.Code);
            Eq("BBBBBB", w.Rooms.Create("binh", World.Request()).Value!.Code);
        });

        t.Test("MC-35: danh sách chỉ có phòng công khai chưa đóng; tìm và lọc", () =>
        {
            var w = new World();
            var a = w.Rooms.Create("an", World.Request("Phòng Cao Thủ", minutes: 5)).Value!;
            w.Rooms.Create("binh", World.Request("Phòng bí mật", RoomType.Private, "1234"));
            var c = w.Rooms.Create("chi", World.Request("Phòng tập chơi", minutes: null)).Value!;
            Eq(2, w.Rooms.List().Count);
            Eq(a.Code, w.Rooms.List("cao thủ").Single().Code);
            Eq(c.Code, w.Rooms.List(c.Code.ToLowerInvariant()).Single().Code);
            Eq(a.Code, w.Rooms.List(timeMinutes: 5).Single().Code);
            Eq(c.Code, w.Rooms.List(timeMinutes: 0).Single().Code);
            w.Rooms.Join("dung", a.Code, null);
            Eq(c.Code, w.Rooms.List(status: RoomStatus.Waiting).Single().Code);
            w.Rooms.Leave("chi", c.Code);
            Eq(a.Code, w.Rooms.List().Single().Code);
            True(!typeof(RoomView).GetProperties().Any(p => p.Name.Contains("Password")), "không trả mật khẩu");
        });

        t.Test("MC-35: phòng riêng tư cần đúng mã và mật khẩu; mã lỗi riêng", () =>
        {
            var w = new World();
            var code = w.Rooms.Create("an", World.Request(type: RoomType.Private, password: "bimat1")).Value!.Code;
            Eq("ROOM_NOT_FOUND", w.Rooms.Join("binh", "ZZZZZZ", "bimat1").Error!.Code);
            Eq("WRONG_PASSWORD", w.Rooms.Join("binh", code, "sai").Error!.Code);
            Eq("WRONG_PASSWORD", w.Rooms.Join("binh", code, null).Error!.Code);
            w.Rooms.Create("chi", World.Request());
            Eq("ALREADY_IN_ROOM", w.Rooms.Join("chi", code, "bimat1").Error!.Code);
            Eq(RoomStatus.Full, w.Rooms.Join("binh", code, "bimat1").Value!.Status);
            Eq("ROOM_FULL", w.Rooms.Join("dung", code, "bimat1").Error!.Code);
            w.StartMatch(code);
            Eq("ROOM_PLAYING", w.Rooms.Join("dung", code, "bimat1").Error!.Code);
            w.Rooms.Leave("an", code);
            w.Rooms.Leave("binh", code);
            Eq("ROOM_CLOSED", w.Rooms.Join("dung", code, "bimat1").Error!.Code);
        });

        t.Test("MC-35: nhiều người cùng vào chỗ cuối thì chỉ một người vào được", () =>
        {
            for (var round = 0; round < 50; round++)
            {
                var w = new World();
                var code = w.Rooms.Create("an", World.Request()).Value!.Code;
                var ok = 0;
                Parallel.For(0, 8, i => { if (w.Rooms.Join("u" + i, code, null).Ok) Interlocked.Increment(ref ok); });
                Eq(1, ok);
                Eq(2, w.Rooms.Find(code)!.Members.Count);
            }
        });

        t.Test("MC-36: chủ rời thì người còn lại làm chủ, ô trống, hủy sẵn sàng", () =>
        {
            var w = new World();
            var code = w.FullRoom();
            w.Rooms.SetReady("binh", code, true);
            w.Rooms.Leave("an", code);
            var room = w.Rooms.Find(code)!;
            Eq("binh", room.OwnerId);
            Eq(RoomStatus.Waiting, room.Status);
            Eq(false, room.Members.Single().Ready);
            Eq(1, w.Events.Count("RoomMemberLeft", "binh"));
            True(w.Rooms.Create("an", World.Request()).Ok, "người rời tạo được phòng mới");
        });

        t.Test("MC-36: người cuối rời thì đóng ngay", () =>
        {
            var w = new World();
            var code = w.Rooms.Create("an", World.Request()).Value!.Code;
            w.Rooms.Leave("an", code);
            Eq(RoomStatus.Closed, w.Rooms.Find(code)!.Status);
            Eq(1, w.Events.Count("RoomClosed", "an"));
        });

        t.Test("MC-36: một người, 30 phút không hoạt động thì tự đóng", () =>
        {
            var w = new World();
            var code = w.Rooms.Create("an", World.Request()).Value!.Code;
            var full = w.FullRoom(a: "chi", b: "dung");
            w.Time.Advance(29 * 60);
            Eq(0, w.Rooms.CloseIdle().Count);
            w.Time.Advance(60);
            Eq(code, w.Rooms.CloseIdle().Single());
            Eq(RoomStatus.Full, w.Rooms.Find(full)!.Status);
            True(w.Rooms.RoomOf("an") is null);
        });

        t.Test("MC-36: rời khi đang thi đấu là đầu hàng, đối thủ thắng", () =>
        {
            var w = new World();
            var code = w.FullRoom();
            var match = w.StartMatch(code);
            True(w.Rooms.Leave("an", code).Ok);
            var result = w.Matches.Get("binh", match.Id).Value!.Result!;
            Eq(Side.Black, result.Winner!.Value);
            Eq(Logic.Matches.EndReason.Resign, result.Reason);
            Eq(RoomStatus.Waiting, w.Rooms.Find(code)!.Status);
        });
    }
}
