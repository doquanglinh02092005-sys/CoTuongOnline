import 'dart:async';

import 'package:flutter/widgets.dart';

import '../services/hub_contract.dart';
import '../services/realtime_hub.dart';
import '../services/room_controller.dart';
import 'call_media.dart';

enum CallPhase {
  idle,

  /// Mình gọi, bên kia đang đổ chuông.
  ringing,

  /// Bên kia gọi, chờ mình trả lời.
  incoming,
  connecting,
  connected,
  reconnecting,
}

/// Điều khiển một cuộc gọi thoại/video giữa hai người trong phòng.
class CallController extends ChangeNotifier {
  static const ringTimeout = Duration(seconds: 30);
  static const reconnectTimeout = Duration(seconds: 30);

  final RoomController room;
  final CallMedia Function() createMedia;

  CallPhase phase = CallPhase.idle;
  String peer = '';
  bool isCaller = false;

  /// Chế độ gọi: true là video, false là thoại.
  bool video = true;
  bool micOn = true;
  bool camOn = true;
  bool peerMicOn = true;
  bool peerCamOn = true;
  bool weakNetwork = false;

  /// Các bàn cờ đang hiển thị, để khung video tránh ra. Lúc chuyển màn hình
  /// có thể tạm thời có hai bàn.
  final boardKeys = <GlobalKey>[];

  CallMedia? _media;
  Timer? _ringTimer;
  Timer? _statsTimer;
  Timer? _reconnectTimer;
  Timer? _restartTimer;
  int _session = 0;

  /// Tín hiệu phải xử lý lần lượt, không chồng lên nhau.
  Future<void> _queue = Future.value();

  final _notices = StreamController<String>.broadcast();
  late final StreamSubscription<HubEvent> _subscription;

  CallController(this.room, {CallMedia Function()? createMedia})
    : createMedia = createMedia ?? WebRtcMedia.new {
    _subscription = room.hub.events.listen((e) {
      if (e.name == HubEventName.callSignal) _onSignal(e.data);
    });
    room.addListener(_onRoom);
  }

  Stream<String> get notices => _notices.stream;
  CallMedia? get media => _media;
  bool get inCall => phase != CallPhase.idle && phase != CallPhase.incoming;

  String get statusText => switch (phase) {
    CallPhase.idle => '',
    CallPhase.ringing => 'Đang đổ chuông...',
    CallPhase.incoming => video ? 'Cuộc gọi video đến' : 'Cuộc gọi thoại đến',
    CallPhase.connecting => 'Đang kết nối...',
    CallPhase.connected => weakNetwork ? 'Mạng yếu' : 'Đang trong cuộc gọi',
    CallPhase.reconnecting => 'Đang kết nối lại...',
  };

  void _onRoom() {
    // Người kia rời phòng hoặc mình đăng xuất thì cuộc gọi không còn ý nghĩa.
    if (phase != CallPhase.idle && room.room?.member(peer) == null) {
      _finish('Cuộc gọi đã kết thúc');
    }
  }

  Future<void> _signal(String type, [Object? payload]) async {
    try {
      await room.hub.invoke(HubMethod.sendCallSignal, [
        type,
        payload ?? <String, dynamic>{},
      ]);
    } on HubException {
      // Mất Hub: cuộc gọi vẫn chạy trực tiếp giữa hai máy.
    }
  }

  Future<void> call({required bool withVideo}) async {
    if (phase != CallPhase.idle) return;
    final opponent = room.room?.opponentOf(room.me);
    if (opponent == null) {
      _notices.add('Chưa có ai trong phòng để gọi');
      return;
    }
    _reset();
    peer = opponent.username;
    isCaller = true;
    video = withVideo;
    camOn = withVideo;
    peerCamOn = withVideo;
    phase = CallPhase.ringing;
    notifyListeners();

    final session = _session;
    if (!await _openMedia() || session != _session) return;
    await _signal('ring', {'video': withVideo});
    if (session != _session) return;
    _ringTimer = Timer(ringTimeout, () {
      _signal('end');
      _finish('$peer không trả lời');
    });
  }

  Future<void> accept() async {
    if (phase != CallPhase.incoming) return;
    _ringTimer?.cancel();
    phase = CallPhase.connecting;
    notifyListeners();
    final session = _session;
    if (!await _openMedia()) {
      await _signal('reject', {'reason': 'media'});
      return;
    }
    if (session != _session) return;
    await _signal('accept');
    _startReconnectTimer();
  }

  void reject() {
    if (phase != CallPhase.incoming) return;
    _signal('reject');
    _finish(null);
  }

  void hangUp() {
    if (phase == CallPhase.idle) return;
    _signal('end');
    _finish('Đã kết thúc cuộc gọi');
  }

  /// Mở thiết bị; nếu bị từ chối quyền thì báo lỗi và kết thúc cuộc gọi.
  Future<bool> _openMedia() async {
    final media = createMedia();
    final session = _session;
    _media = media;
    media.onStreams = notifyListeners;
    media.onCandidate = (c) => _signal('ice', c);
    media.onLink = _onLink;
    try {
      await media.open(video: video);
      return true;
    } on MediaException catch (e) {
      if (session == _session) _finish(e.message);
      return false;
    }
  }

  void _onSignal(Map<String, dynamic> data) {
    final from = data['from'] as String;
    final type = data['type'] as String;
    final raw = data['payload'];
    final payload = raw is Map
        ? Map<String, dynamic>.from(raw)
        : <String, dynamic>{};

    if (type == 'ring') {
      if (phase != CallPhase.idle) {
        _signal('busy');
        return;
      }
      _reset();
      peer = from;
      isCaller = false;
      video = payload['video'] == true;
      camOn = video;
      peerCamOn = video;
      phase = CallPhase.incoming;
      _ringTimer = Timer(ringTimeout + const Duration(seconds: 5), () {
        _finish('Cuộc gọi nhỡ từ $peer');
      });
      notifyListeners();
      return;
    }

    if (phase == CallPhase.idle) {
      // Mình vừa F5 nên không còn cuộc gọi, báo để bên kia khỏi chờ.
      if (type == 'sdp' || type == 'restart') _signal('end');
      return;
    }
    if (from != peer) return;
    switch (type) {
      case 'reject':
        _finish(
          payload['reason'] == 'media'
              ? '$peer không mở được Micro/Camera'
              : '$peer đã từ chối cuộc gọi',
        );
      case 'busy':
        _finish('$peer đang bận');
      case 'end':
        _finish(
          phase == CallPhase.incoming
              ? 'Cuộc gọi nhỡ từ $peer'
              : '$peer đã kết thúc cuộc gọi',
        );
      case 'media':
        peerMicOn = payload['mic'] == true;
        peerCamOn = payload['cam'] == true;
        notifyListeners();
      case 'accept':
        if (phase != CallPhase.ringing) return;
        _ringTimer?.cancel();
        phase = CallPhase.connecting;
        _startReconnectTimer();
        notifyListeners();
        _enqueue((media) async => _signal('sdp', await media.createOffer()));
      case 'sdp':
        _enqueue((media) async {
          if (payload['type'] == 'offer') {
            await _signal('sdp', await media.acceptOffer(payload));
          } else {
            await media.acceptAnswer(payload);
          }
        });
      case 'ice':
        _enqueue((media) => media.addCandidate(payload));
      case 'restart':
        if (isCaller) _restartIce();
    }
  }

  void _enqueue(Future<void> Function(CallMedia media) action) {
    final session = _session;
    _queue = _queue.then((_) async {
      final media = _media;
      if (session != _session || media == null) return;
      try {
        await action(media);
      } catch (e) {
        debugPrint('Lỗi thương lượng cuộc gọi: $e');
      }
    });
  }

  void _onLink(MediaLink link) {
    if (!inCall) return;
    switch (link) {
      case MediaLink.connected:
        _reconnectTimer?.cancel();
        _restartTimer?.cancel();
        phase = CallPhase.connected;
        _startStats();
        // Bên kia có thể đã bỏ lỡ thay đổi khi đang kết nối.
        _sendMediaState();
      case MediaLink.interrupted:
      case MediaLink.failed:
        if (phase == CallPhase.reconnecting) return;
        phase = CallPhase.reconnecting;
        weakNetwork = false;
        _statsTimer?.cancel();
        _startReconnectTimer();
        _requestRestart();
        _restartTimer = Timer.periodic(
          const Duration(seconds: 6),
          (_) => _requestRestart(),
        );
      case MediaLink.connecting:
        return;
    }
    notifyListeners();
  }

  /// Chỉ người gọi tạo offer, tránh hai bên cùng gửi một lúc.
  void _requestRestart() => isCaller ? _restartIce() : _signal('restart');

  void _restartIce() => _enqueue(
    (media) async => _signal('sdp', await media.createOffer(restart: true)),
  );

  void _startReconnectTimer() {
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(reconnectTimeout, () {
      _signal('end');
      _finish('Không kết nối được cuộc gọi');
    });
  }

  void _startStats() {
    _statsTimer?.cancel();
    _statsTimer = Timer.periodic(const Duration(seconds: 3), (_) async {
      final weak = await _media?.isWeak() ?? false;
      if (phase != CallPhase.connected || weak == weakNetwork) return;
      weakNetwork = weak;
      notifyListeners();
    });
  }

  void _sendMediaState() => _signal('media', {'mic': micOn, 'cam': camOn});

  void toggleMic() {
    micOn = !micOn;
    _media?.setMic(micOn);
    _sendMediaState();
    notifyListeners();
  }

  Future<void> toggleCamera() => _setCamera(!camOn);

  /// Chuyển giữa gọi thoại và gọi video.
  Future<void> toggleVideoMode() async {
    final next = !video;
    await _setCamera(next);
    if (camOn != next) return;
    video = next;
    notifyListeners();
  }

  Future<void> _setCamera(bool on) async {
    final media = _media;
    if (media == null) return;
    try {
      await media.setCamera(on);
    } on MediaException catch (e) {
      _notices.add(e.message);
      return;
    }
    if (_media != media) return;
    camOn = on;
    if (on) video = true;
    _sendMediaState();
    notifyListeners();
  }

  void _reset() {
    _session++;
    micOn = true;
    peerMicOn = true;
    weakNetwork = false;
  }

  void _finish(String? notice) {
    if (phase == CallPhase.idle) return;
    _session++;
    for (final t in [_ringTimer, _statsTimer, _reconnectTimer, _restartTimer]) {
      t?.cancel();
    }
    final media = _media;
    _media = null;
    phase = CallPhase.idle;
    notifyListeners();
    if (notice != null) _notices.add(notice);
    media?.close();
  }

  @override
  void dispose() {
    _finish(null);
    _subscription.cancel();
    room.removeListener(_onRoom);
    _notices.close();
    super.dispose();
  }
}
