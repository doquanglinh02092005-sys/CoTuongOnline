/// Tên hàm và sự kiện mà giao diện dùng để nói chuyện với Hub.
///
/// ĐÂY LÀ TÊN TẠM do phần giao diện đặt. Khi nhóm Backend chốt tên chính thức,
/// chỉ cần sửa các chuỗi trong file này. Dữ liệu trả về theo `toJson()` của
/// các lớp trong thư mục models.
abstract final class HubMethod {
  /// () -> {room, messages, game}; gọi sau mỗi lần kết nối hoặc kết nối lại.
  static const getState = 'GetState';

  /// (minutes) -> Room
  static const createRoom = 'CreateRoom';

  /// (code) -> Room
  static const joinRoom = 'JoinRoom';
  static const leaveRoom = 'LeaveRoom';

  /// (ready)
  static const setReady = 'SetReady';
  static const startGame = 'StartGame';

  /// (username)
  static const inviteFriend = 'InviteFriend';

  /// (inviteId, accept) -> Room hoặc null
  static const respondInvite = 'RespondInvite';

  /// (text)
  static const sendMessage = 'SendMessage';

  /// (messageId)
  static const recallMessage = 'RecallMessage';

  /// (gameId, fromRow, fromCol, toRow, toCol)
  static const makeMove = 'MakeMove';
  static const resign = 'Resign';
  static const offerDraw = 'OfferDraw';

  /// (gameId, accept)
  static const respondDraw = 'RespondDraw';

  /// (type, payload) chuyển nguyên vẹn tới người còn lại trong phòng.
  static const sendCallSignal = 'SendCallSignal';
}

abstract final class HubEventName {
  /// Room
  static const roomUpdated = 'RoomUpdated';

  /// {username, action: joined | left | online | offline}
  static const memberChanged = 'MemberChanged';

  /// RoomInvite
  static const inviteReceived = 'InviteReceived';

  /// {username, accepted}
  static const inviteAnswered = 'InviteAnswered';

  /// ChatMessage
  static const messageReceived = 'MessageReceived';

  /// {id}
  static const messageRecalled = 'MessageRecalled';

  /// GameSnapshot
  static const gameStarted = 'GameStarted';

  /// GameSnapshot, gửi sau mỗi nước đi hoặc khi trạng thái ván thay đổi.
  static const gameUpdated = 'GameUpdated';

  /// {username}
  static const drawDeclined = 'DrawDeclined';

  /// {from, type, payload}
  static const callSignal = 'CallSignal';

  static const all = [
    roomUpdated,
    memberChanged,
    inviteReceived,
    inviteAnswered,
    messageReceived,
    messageRecalled,
    gameStarted,
    gameUpdated,
    drawDeclined,
    callSignal,
  ];
}
