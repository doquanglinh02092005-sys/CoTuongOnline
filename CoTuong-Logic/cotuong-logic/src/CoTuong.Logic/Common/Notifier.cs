namespace CoTuong.Logic.Common;

// Đẩy sự kiện realtime (SignalR). Chỉ gửi đúng cho những người được liệt kê.
// Cài đặt phải giữ đúng thứ tự gọi và không được chặn (đẩy vào hàng đợi rồi trả về ngay).
public interface INotifier
{
    void Notify(IReadOnlyCollection<string> userIds, string eventName, object data);
}

public sealed class NullNotifier : INotifier
{
    public void Notify(IReadOnlyCollection<string> userIds, string eventName, object data) { }
}
