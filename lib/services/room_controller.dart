import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/chat_message.dart';
import '../models/game_snapshot.dart';
import '../models/room.dart';
import 'auth_session.dart';
import 'hub_contract.dart';
import 'realtime_hub.dart';

/// Phòng hiện tại, chat và lời mời, cập nhật theo sự kiện từ Hub.
class RoomController extends ChangeNotifier {
  final RealtimeHub hub;
  final AuthSession auth;

  Room? room;
  List<ChatMessage> messages = const [];

  /// Tin của mình chưa thấy máy chủ phát lại: đang gửi hoặc gửi lỗi.
  List<OutgoingMessage> outgoing = const [];

  /// Ván đấu mới nhất của phòng, kể cả ván vừa kết thúc.
  GameSnapshot? game;

  /// Thời điểm nhận [game], để tính đồng hồ từ số mili giây máy chủ gửi.
  DateTime gameReceivedAt = DateTime.now();

  final _notices = StreamController<String>.broadcast();
  final _invites = StreamController<RoomInvite>.broadcast();
  final _started = StreamController<GameSnapshot>.broadcast();
  late final StreamSubscription<HubEvent> _subscription;

  /// Thông báo ngắn: người vào/rời phòng, lời mời bị từ chối, hòa bị từ chối.
  Stream<String> get notices => _notices.stream;
  Stream<RoomInvite> get invites => _invites.stream;
  Stream<GameSnapshot> get gameStarted => _started.stream;

  RoomController(this.hub, this.auth) {
    _subscription = hub.events.listen(_onEvent);
    hub.status.addListener(_onStatus);
    auth.addListener(_onAuth);
  }

  String get me => auth.user?.username ?? '';

  /// Kết nối Hub và khôi phục phòng, ván đang dở.
  Future<void> start() async {
    if (!auth.isLoggedIn) return;
    await hub.connect();
  }

  void _onAuth() {
    if (auth.isLoggedIn) {
      unawaited(start());
    } else {
      unawaited(hub.disconnect());
      room = null;
      game = null;
      messages = const [];
      outgoing = const [];
      notifyListeners();
    }
  }

  void _onStatus() {
    if (hub.status.value == HubStatus.connected) unawaited(syncState());
    notifyListeners();
  }

  /// Lấy lại toàn bộ trạng thái sau khi kết nối hoặc kết nối lại.
  Future<void> syncState() async {
    final Object? result;
    try {
      result = await hub.invoke(HubMethod.getState);
    } on HubException {
      return;
    }
    if (result is! Map) return;
    final roomJson = result['room'];
    final gameJson = result['game'];
    room = roomJson is Map ? Room.fromJson(Map.from(roomJson)) : null;
    final known = {for (final m in messages) m.id};
    messages = [
      for (final m in result['messages'] as List? ?? const [])
        ChatMessage.fromJson(Map.from(m as Map)),
    ];
    // Tin đã tới máy chủ trong lúc mất mạng thì không còn là tin chờ.
    for (final m in messages) {
      if (!known.contains(m.id)) _settle(m, evenFailed: true);
    }
    outgoing = [
      for (final o in outgoing)
        if (o.status != SendStatus.sent) o,
    ];
    _setGame(
      gameJson is Map ? GameSnapshot.fromJson(Map.from(gameJson)) : null,
    );
    notifyListeners();
  }

  void _setGame(GameSnapshot? value) {
    game = value;
    gameReceivedAt = DateTime.now();
  }

  void _onEvent(HubEvent event) {
    final data = event.data;
    switch (event.name) {
      case HubEventName.roomUpdated:
        room = Room.fromJson(data);
      case HubEventName.memberChanged:
        final name = data['username'];
        final text = switch (data['action']) {
          'joined' => '$name đã vào phòng',
          'left' => '$name đã rời phòng',
          'offline' => '$name bị mất kết nối',
          'online' => '$name đã kết nối lại',
          _ => null,
        };
        if (text != null) _notices.add(text);
        return;
      case HubEventName.inviteReceived:
        _invites.add(RoomInvite.fromJson(data));
        return;
      case HubEventName.inviteAnswered:
        final accepted = data['accepted'] == true;
        _notices.add(
          '${data['username']} đã ${accepted ? 'chấp nhận' : 'từ chối'} lời mời',
        );
        return;
      case HubEventName.messageReceived:
        final message = ChatMessage.fromJson(data);
        if (messages.any((m) => m.id == message.id)) return;
        messages = [...messages, message];
        _settle(message);
      case HubEventName.messageRecalled:
        messages = [
          for (final m in messages) m.id == data['id'] ? m.asRecalled() : m,
        ];
      case HubEventName.gameStarted:
        _setGame(GameSnapshot.fromJson(data));
        _started.add(game!);
      case HubEventName.gameUpdated:
        _setGame(GameSnapshot.fromJson(data));
      case HubEventName.drawDeclined:
        _notices.add('${data['username']} không đồng ý hòa');
        return;
      default:
        return;
    }
    notifyListeners();
  }

  Future<void> createRoom(int minutes) async =>
      _enter(await hub.invoke(HubMethod.createRoom, [minutes]));

  Future<void> joinRoom(String code) async =>
      _enter(await hub.invoke(HubMethod.joinRoom, [code]));

  Future<void> _enter(Object? json) async {
    room = Room.fromJson(Map.from(json! as Map));
    messages = const [];
    outgoing = const [];
    _setGame(null);
    notifyListeners();
    // Lấy tin nhắn đã có trong phòng trước khi mình vào.
    await syncState();
  }

  Future<void> leaveRoom() async {
    room = null;
    messages = const [];
    outgoing = const [];
    _setGame(null);
    notifyListeners();
    try {
      await hub.invoke(HubMethod.leaveRoom);
    } on HubException {
      // Đang mất mạng: máy chủ sẽ tự cho rời phòng khi quá thời gian chờ.
    }
  }

  Future<void> setReady(bool ready) => hub.invoke(HubMethod.setReady, [ready]);

  Future<void> startGame() => hub.invoke(HubMethod.startGame);

  Future<void> invite(String username) =>
      hub.invoke(HubMethod.inviteFriend, [username]);

  Future<void> answerInvite(RoomInvite invite, bool accept) async {
    final result = await hub.invoke(HubMethod.respondInvite, [
      invite.id,
      accept,
    ]);
    if (accept) await _enter(result);
  }

  /// Tin hiện ngay với trạng thái "Đang gửi"; gửi lỗi thì nằm lại để thử lại.
  Future<void> sendMessage(String text) async {
    final message = OutgoingMessage(text.trim());
    if (message.text.isEmpty) return;
    outgoing = [...outgoing, message];
    await resend(message);
  }

  Future<void> resend(OutgoingMessage message) async {
    message.status = SendStatus.sending;
    notifyListeners();
    try {
      await hub.invoke(HubMethod.sendMessage, [message.text]);
      message.status = SendStatus.sent;
    } on Exception {
      message.status = SendStatus.failed;
    }
    if (outgoing.contains(message)) notifyListeners();
  }

  void discardOutgoing(OutgoingMessage message) {
    outgoing = [
      for (final o in outgoing)
        if (o != message) o,
    ];
    notifyListeners();
  }

  /// Máy chủ đã phát lại tin của mình nên bỏ bản chờ tương ứng.
  void _settle(ChatMessage message, {bool evenFailed = false}) {
    if (message.sender != me) return;
    final i = outgoing.indexWhere(
      (o) =>
          o.text == message.text &&
          (evenFailed || o.status != SendStatus.failed),
    );
    if (i >= 0) outgoing = [...outgoing]..removeAt(i);
  }

  Future<void> recallMessage(String id) =>
      hub.invoke(HubMethod.recallMessage, [id]);

  @override
  void dispose() {
    _subscription.cancel();
    hub.status.removeListener(_onStatus);
    auth.removeListener(_onAuth);
    _notices.close();
    _invites.close();
    _started.close();
    super.dispose();
  }
}
