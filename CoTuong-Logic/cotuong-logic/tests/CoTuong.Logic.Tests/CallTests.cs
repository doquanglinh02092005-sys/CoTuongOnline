using CoTuong.Logic.Calls;
using static CoTuong.Logic.Tests.TestRunner;

namespace CoTuong.Logic.Tests;

public static class CallTests
{
    public static void Run(TestRunner t)
    {
        t.Test("MC-135: chỉ gọi được khi phòng cho phép và đủ 2 người", () =>
        {
            var w = new World();
            var alone = w.Rooms.Create("chi", World.Request()).Value!.Code;
            Eq("NOT_ENOUGH_PLAYERS", w.Calls.Invite("chi", alone, CallKind.Video).Error!.Code);
            var off = w.FullRoom(video: false);
            Eq("CALL_DISABLED", w.Calls.Invite("an", off, CallKind.Voice).Error!.Code);
            Eq("NOT_IN_ROOM", w.Calls.Invite("la", off, CallKind.Voice).Error!.Code);
        });

        t.Test("MC-135: mời, chấp nhận, kết thúc; thoại và video chung luồng", () =>
        {
            foreach (var kind in new[] { CallKind.Voice, CallKind.Video })
            {
                var w = new World();
                var code = w.FullRoom();
                var call = w.Calls.Invite("an", code, kind).Value!;
                Eq(1, w.Events.Count("CallInvite", "binh"));
                Eq("CALL_EXISTS", w.Calls.Invite("binh", code, kind).Error!.Code);
                Eq("CALL_NOT_ALLOWED", w.Calls.Accept("an", call.Id).Error!.Code);
                Eq("CALL_NOT_ALLOWED", w.Calls.Signal("an", call.Id, "sdp").Error!.Code);
                Eq(CallState.Active, w.Calls.Accept("binh", call.Id).Value!.State);
                True(w.Calls.Signal("an", call.Id, "sdp").Ok);
                Eq(1, w.Events.Count("CallSignal", "binh"));
                Eq("CALL_NOT_FOUND", w.Calls.End("la", call.Id).Error!.Code);
                True(w.Calls.End("binh", call.Id).Ok);
                Eq(1, w.Events.Count("CallEnded", "an"));
            }
        });

        t.Test("MC-135: từ chối và hủy đều báo bên kia", () =>
        {
            var w = new World();
            var code = w.FullRoom();
            var first = w.Calls.Invite("an", code, CallKind.Video).Value!;
            True(w.Calls.Reject("binh", first.Id).Ok);
            Eq(1, w.Events.Count("CallRejected", "an"));
            var second = w.Calls.Invite("an", code, CallKind.Video).Value!;
            True(w.Calls.Cancel("an", second.Id).Ok);
            Eq(1, w.Events.Count("CallCancelled", "binh"));
        });

        t.Test("MC-135: quá 30 giây thì 'Không trả lời'", () =>
        {
            var w = new World();
            var code = w.FullRoom();
            var call = w.Calls.Invite("an", code, CallKind.Voice).Value!;
            w.Time.Advance(29);
            w.Calls.Tick();
            Eq(0, w.Events.Count("CallNoAnswer"));
            w.Time.Advance(1);
            Eq("CALL_NOT_FOUND", w.Calls.Accept("binh", call.Id).Error!.Code);
            Eq(1, w.Events.Count("CallNoAnswer", "an"));
            True(w.Calls.Invite("an", code, CallKind.Voice).Ok);
        });

        t.Test("MC-135: rời phòng hoặc kết thúc ván thì cuộc gọi tự kết thúc", () =>
        {
            var w = new World();
            var code = w.FullRoom();
            var match = w.StartMatch(code);
            w.Calls.Invite("an", code, CallKind.Voice);
            w.Matches.Resign("an", match.Id);
            Eq(1, w.Events.Count("CallEnded", "binh"));
            w.Calls.Invite("an", code, CallKind.Voice);
            w.Rooms.Leave("binh", code);
            Eq(2, w.Events.Count("CallEnded", "an"));
        });
    }
}
