# CoTuong.Logic – code cho các task của mình trong dự án MC

**Bản C# để tham khảo, chưa ghép vào dự án.** Backend của nhóm (`backend/`) viết bằng Dart, nên code này
không chạy chung với nó. Muốn dùng trong dự án thì phải viết lại phần cần thiết bằng Dart.
Task chỉ nên chuyển Done sau khi đã ghép vào dự án và kiểm thử lại.

## Chạy (cần .NET 8 SDK, không cần gói NuGet nào)

    dotnet run --project tests/CoTuong.Logic.Tests     # 97 kiểm thử
    dotnet run --project samples/WebSample             # mở http://localhost:5099/register.html

- Bộ kiểm thử là chương trình console tự viết, nên dùng `dotnet run`, không phải `dotnet test`.
  Đặt `PERFT4=1` để chạy thêm kiểm thử đếm 3.290.240 nước ở độ sâu 4.
- Web mẫu giữ dữ liệu **trong bộ nhớ** (tắt là mất) và **đăng nhập giả** bằng header `X-Demo-User`
  (SignalR dùng `accessTokenFactory`), giá trị là id người dùng. Ai cũng giả được người khác,
  nên chỉ chạy ở Development trên máy mình, không đưa ra internet.
- Muốn nhận mã OTP thì cấu hình SMTP trong `samples/WebSample/appsettings.json`. Mật khẩu SMTP để trong
  user-secrets, không commit (chạy trong thư mục `samples/WebSample`):

      dotnet user-secrets init
      dotnet user-secrets set "Smtp:Password" "..."

  Dùng cổng 587 (STARTTLS); `SmtpClient` không hỗ trợ SSL trực tiếp ở cổng 465.
  Chưa cấu hình thì đăng ký vẫn tạo tài khoản, màn hình OTP báo gửi thư lỗi.

## Task ↔ code (đường dẫn trong src/CoTuong.Logic nếu không ghi khác)

| Task | Code | Còn phải làm trước khi Done |
|---|---|---|
| MC-23–27 luật Mã, Tượng, Xe, Pháo, Tốt | Chess/MoveRules.cs | So với hàm MC-75 và kiểu bàn cờ của dự án |
| MC-80 lượt đi, ăn quân | Chess/Game.cs | Ghép với trạng thái ván và Hub |
| MC-7, 49 đăng ký | Accounts/Registration.cs; web: Endpoints.cs | Database có UNIQUE cho username, email; băm mật khẩu theo MC-62 |
| MC-8, 50, 51 OTP, kích hoạt | Accounts/OtpService.cs, Email.cs | Database cho OTP, SMTP thật, gửi thử một thư |
| MC-52, 66 ảnh đại diện | Accounts/Avatar.cs | Chọn nơi lưu ảnh khi triển khai |
| MC-65 hồ sơ | Accounts/Profile.cs, ProfileRules.cs | Gắn đăng nhập thật (MC-63) |
| MC-57 nối đăng ký + OTP | web: wwwroot/auth-flow.js, register.html, verify.html | Thay trang mẫu bằng giao diện MC-54, MC-55 |
| MC-34–36 phòng | Rooms/RoomService.cs | Database; `SetReady` đang tạm thay MC-37 |
| MC-81, 82 kết quả, đầu hàng, hòa | Matches/MatchService.cs | Dùng kiểm tra chiếu bí MC-76 và đồng hồ MC-77 của nhóm |
| MC-83, 84 lưu, tải, lịch sử ván | Matches/SavedGames.cs | Database |
| MC-129, 130 kiểm tra tin, từ cấm | Chat/ChatSanitizer.cs, RateLimiter.cs, BannedWordFilter.cs, ChatService.cs | Điền danh sách từ cấm |
| MC-103, 128, 131 chat, lịch sử, thu hồi | Chat/ChatHistory.cs; web: Realtime.cs | Database theo MC-119 |
| MC-108, 132–134 đấu với máy | Bot/BotGameService.cs | Thay `SimpleBotEngine` bằng thuật toán MC-107, 120–123 |
| MC-135 mời và ngắt cuộc gọi | Calls/CallService.cs | Nối giao diện gọi |
| MC-115 thử WebRTC | web: wwwroot/poc/webrtc.html, PocSignaling.cs | **Phải thử trên 2 mạng thật** (xem dưới) |

Backend Dart của nhóm **đã có** kiểm tra nước đi (MC-75), đồng hồ (MC-77) và lưu nước đi (MC-78), cùng đăng nhập,
vào/rời phòng, sẵn sàng/bắt đầu và xử lý mất kết nối. So sánh trước khi chuyển sang để tránh có hai bản.

`SimpleBotEngine` chỉ để chạy được luồng đấu máy. Nó chơi yếu, có lúc đổi quân lỗ.

## Làm MC-115 (cần 2 máy ở 2 mạng khác nhau)

1. Trên máy của bạn, chạy chế độ chỉ có trang thử (không có API, Hub hay đăng nhập giả):

       dotnet run --project samples/WebSample -- --Poc:Only=true

2. Tạo địa chỉ HTTPS công khai, ví dụ bằng Cloudflare Quick Tunnel (cài `cloudflared`, không cần tài khoản):

       cloudflared tunnel --url http://localhost:5099

3. Cả 2 máy mở `<địa chỉ https>/poc/webrtc.html` bằng Chrome, một máy dùng 4G hoặc mạng trường.
   Nhập cùng một mã, cho phép camera và micro, giữ ít nhất 5 phút và nghe, nhìn thử cả hai chiều.
4. Ghi vào task: máy chủ STUN/TURN đã dùng, giới hạn miễn phí, độ trễ cảm nhận (và ô "Trễ khứ hồi"),
   ô "Đường đi" (`relay` là đi qua TURN) và lỗi gặp phải. Sau một ngày không nối được thì báo PM.

Mặc định chỉ có STUN của Google, mạng di động thường cần thêm TURN. Hai lựa chọn có gói miễn phí
(xem lại điều kiện khi đăng ký): Cloudflare Realtime TURN (1.000 GB/tháng) hoặc Metered Open Relay
(20 GB/tháng). Khai báo bằng biến môi trường trước khi chạy (cú pháp PowerShell), không commit:

    $env:Poc__IceServers__1__Urls = "turn:..."
    $env:Poc__IceServers__1__Username = "..."
    $env:Poc__IceServers__1__Credential = "..."

Ai có đường dẫn tunnel đều đọc được thông tin TURN, nên dùng thông tin tạm thời và tắt tunnel khi thử xong.

## Nếu dùng trong một project .NET

1. Thêm `src/CoTuong.Logic` vào solution và tham chiếu từ project web.
2. Xem `samples/WebSample/Program.cs` (đăng ký dịch vụ), `Endpoints.cs` (API), `Realtime.cs`
   (Hub, gửi sự kiện đúng thứ tự, tác vụ mỗi giây cho hết giờ và đổ chuông).
3. Cài các interface `I...Store` bằng database. `INotifier` phải giữ đúng thứ tự gọi và không chặn.
4. Phần theo dõi mất kết nối (MC-79) gọi `MatchService.EndByDisconnect` sau 60 giây.

## Giả định, cần xác nhận với BA / nhóm

- Tên đăng nhập chỉ nhận chữ không dấu.
- Số điện thoại 9–15 chữ số, có thể có dấu +. Giới tính: male, female, other. Họ tên tối đa 100 ký tự.
- Ảnh gửi kèm lúc đăng ký là tùy chọn (`avatarBase64`).
- Độ dài tin tính theo ký tự Unicode (một emoji đơn = 1). `maxlength` của HTML đếm khác với emoji.
- Lọc từ cấm không bắt từ viết không dấu hoặc chèn dấu chấm giữa chữ.
- Đoạn giống thẻ HTML (ví dụ `<abc>`) bị xóa. FE vẫn phải hiển thị tin bằng `textContent`.
- Lịch sử chat theo phòng, nên người mới vào thấy cả tin gửi trước đó.
- Gửi thư lỗi thì không tính 60 giây chờ và giữ nguyên mã cũ.
- Giới hạn tần suất, khóa OTP và trạng thái phòng nằm trong bộ nhớ: chỉ đúng khi server chạy 1 instance.
