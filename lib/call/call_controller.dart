import 'dart:async';

import 'package:flutter/widgets.dart';

import '../services/hub_contract.dart';
import '../services/realtime_hub.dart';
import '../services/room_controller.dart';
import 'call_media.dart';

enum CallPhase {
  idle,

  /// Mình vừa bấm gọi, đang xin quyền và mở micro/camera.
  opening,

  /// Mình gọi, bên kia đang đổ chuông.
  ringing,

  /// Bên kia gọi, chờ mình trả lời.
  incoming,
  connecting,
  connected,
  reconnecting,
}

/// Thông báo của cuộc gọi, hiện ở góc màn hình.
class CallNotice {
  final String text;

  /// Lỗi thiết bị: giữ lại tới khi người dùng đóng để kịp đọc hướng dẫn.
  final bool sticky;

  /// Không có camera nhưng vẫn gọi thoại được.
  final bool offerVoice;

  /// Chỉ báo tin, không phải lỗi hay cuộc gọi kết thúc.
  final bool info;

  const CallNotice(
    this.text, {
    this.sticky = false,
    this.offerVoice = false,
    this.info = false,
  });

  @override
  String toString() => text;
}

/// Điều khiển một cuộc gọi thoại/video giữa hai người trong phòng.
class CallController extends ChangeNotifier {
  static const ringTimeout = Duration(seconds: 30);
  static const connectTimeout = Duration(seconds: 30);
  static const reconnectTimeout = Duration(seconds: 15);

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

  /// Số giây còn lại trước khi cuộc gọi đang đổ chuông tự hủy.
  int ringLeft = 0;

  /// Đã mất kết nối bao nhiêu giây.
  int reconnectSeconds = 0;

  /// Các vùng khung cuộc gọi không được che (bàn cờ, đồng hồ) của từng màn
  /// hình. Lúc chuyển màn hình có thể tạm thời có hai màn.
  final avoidAreas = <List<GlobalKey>>[];

  CallMedia? _media;
  Timer? _ringTimer;
  Timer? _statsTimer;
  Timer? _connectTimer;
  Timer? _reconnectTimer;
  Timer? _restartTimer;
  int _session = 0;
  int _goodSamples = 0;

  /// Tăng mỗi lần đổi thoại/video, để lần đổi mới nhất thắng.
  int _modeVersion = 0;

  /// Tín hiệu phải xử lý lần lượt, không chồng lên nhau.
  Future<void> _queue = Future.value();

  final _notices = StreamController<CallNotice>.broadcast();
  late final StreamSubscription<HubEvent> _subscription;

  CallController(this.room, {CallMedia Function()? createMedia})
    : createMedia = createMedia ?? WebRtcMedia.new {
    _subscription = room.hub.events.listen((e) {
      if (e.name == HubEventName.callSignal) _onSignal(e.data);
    });
    room.addListener(_onRoom);
  }

  Stream<CallNotice> get notices => _notices.stream;
  CallMedia? get media => _media;
  bool get inCall => phase != CallPhase.idle && phase != CallPhase.incoming;

  String get statusText => switch (phase) {
    CallPhase.idle => '',
    CallPhase.opening => video ? 'Đang mở micro, camera…' : 'Đang mở micro…',
    CallPhase.ringing => 'Đang đổ chuông…',
    CallPhase.incoming => '$peer đang gọi ${video ? 'video' : 'thoại'}',
    CallPhase.connecting => 'Đang kết nối…',
    CallPhase.connected => weakNetwork ? 'Mạng yếu' : 'Đang trong cuộc gọi',
    CallPhase.reconnecting =>
      'Đang kết nối lại… ${clockText(reconnectSeconds)}',
  };

  static String clockText(int seconds) =>
      '${(seconds ~/ 60).toString().padLeft(2, '0')}:'
      '${(seconds % 60).toString().padLeft(2, '0')}';

  void _notify(String text) => _notices.add(CallNotice(text));

  void _onRoom() {
    // Người kia rời phòng hoặc mình đăng xuất thì cuộc gọi không còn ý nghĩa.
    if (phase != CallPhase.idle && room.room?.member(peer) == null) {
      _finish('Cuộc gọi đã kết thúc');
    }
  }

  /// Trả về false nếu tín hiệu không gửi được.
  Future<bool> _signal(String type, [Object? payload]) async {
    try {
      await room.hub.invoke(HubMethod.sendCallSignal, [
        type,
        payload ?? <String, dynamic>{},
      ]);
      return true;
    } on HubException {
      // Mất Hub: cuộc gọi vẫn chạy trực tiếp giữa hai máy.
      return false;
    }
  }

  Future<void> call({required bool withVideo}) async {
    if (phase != CallPhase.idle) return;
    final opponent = room.room?.opponentOf(room.me);
    if (opponent == null) {
      _notify('Chưa có ai trong phòng để gọi');
      return;
    }
    _reset();
    peer = opponent.username;
    isCaller = true;
    video = withVideo;
    camOn = withVideo;
    peerCamOn = withVideo;
    phase = CallPhase.opening;
    notifyListeners();

    final session = _session;
    if (!await _openMedia() || session != _session) return;
    phase = CallPhase.ringing;
    _startRing(() {
      _signal('end', {'reason': 'timeout'});
      _finish('$peer không trả lời');
    });
    notifyListeners();
    final sent = await _signal('ring', {'video': withVideo});
    if (!sent && session == _session) {
      _finish('Không gọi được, vui lòng kiểm tra kết nối mạng');
    }
  }

  void _startRing(void Function() onExpired) {
    ringLeft = ringTimeout.inSeconds;
    _ringTimer?.cancel();
    _ringTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      ringLeft = ringTimeout.inSeconds - t.tick;
      if (ringLeft > 0) {
        notifyListeners();
      } else {
        onExpired();
      }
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
    if (session != _session) return;
    _startConnectTimer();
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
      try {
        await media.open(video: video);
      } on MediaException catch (e) {
        // Người nhận không có camera thì vẫn nghe máy, chỉ tắt hình của mình.
        if (isCaller || !e.canVoice || session != _session) rethrow;
        await media.open(video: false);
        if (session != _session) return false;
        camOn = false;
        _notices.add(
          CallNotice(
            '${e.message} Bạn vẫn nghe và nói chuyện bình thường.',
            sticky: true,
          ),
        );
      }
      return true;
    } on MediaException catch (e) {
      if (session == _session) {
        _finish(null);
        _notices.add(
          CallNotice(
            e.message,
            sticky: true,
            offerVoice: isCaller && e.canVoice,
          ),
        );
      }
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
      _startRing(() => _finish('Bạn không trả lời cuộc gọi của $peer'));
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
        _finish(switch (payload['reason']) {
          'timeout' => 'Bạn không trả lời cuộc gọi của $peer',
          'lost' => lostMessage,
          _ when phase == CallPhase.incoming => 'Cuộc gọi nhỡ từ $peer',
          _ => '$peer đã kết thúc cuộc gọi',
        });
      case 'media':
        peerMicOn = payload['mic'] == true;
        peerCamOn = payload['cam'] == true;
        final version = (payload['modeVersion'] as num?)?.toInt() ?? 0;
        if (version > _modeVersion) {
          _modeVersion = version;
          _applyPeerMode(payload['video'] == true);
        }
        notifyListeners();
      case 'accept':
        if (phase != CallPhase.ringing) return;
        _ringTimer?.cancel();
        phase = CallPhase.connecting;
        _startConnectTimer();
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
        _connectTimer?.cancel();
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
        _connectTimer?.cancel();
        _statsTimer?.cancel();
        _startReconnectTimer();
        _requestRestart();
        _restartTimer = Timer.periodic(
          const Duration(seconds: 4),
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

  void _startConnectTimer() {
    _connectTimer?.cancel();
    _connectTimer = Timer(connectTimeout, () {
      _signal('end');
      _finish('Không kết nối được cuộc gọi');
    });
  }

  static const lostMessage =
      'Cuộc gọi đã kết thúc do mất kết nối. Ván cờ vẫn tiếp tục.';

  void _startReconnectTimer() {
    reconnectSeconds = 0;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      reconnectSeconds = t.tick;
      if (reconnectSeconds < reconnectTimeout.inSeconds) {
        notifyListeners();
        return;
      }
      _signal('end', {'reason': 'lost'});
      _finish(lostMessage);
    });
  }

  void _startStats() {
    _statsTimer?.cancel();
    _statsTimer = Timer.periodic(const Duration(seconds: 3), (_) async {
      final media = _media;
      final bool weak;
      try {
        weak = await media?.isWeak() ?? false;
      } catch (_) {
        return;
      }
      if (phase != CallPhase.connected || media != _media) return;
      // Cần vài lần đo tốt liên tiếp mới bỏ cảnh báo, để khỏi nhấp nháy.
      _goodSamples = weak ? 0 : _goodSamples + 1;
      final next = weak || (weakNetwork && _goodSamples < 3);
      if (next == weakNetwork) return;
      weakNetwork = next;
      notifyListeners();
      await media?.setLowQuality(next);
    });
  }

  void _sendMediaState() => _signal('media', {
    'mic': micOn,
    'cam': camOn,
    'video': video,
    'modeVersion': _modeVersion,
  });

  /// Bên kia đổi thoại/video thì bên này đổi theo. Không tự bật camera của
  /// mình, người dùng tự bấm bật.
  void _applyPeerMode(bool next) {
    if (next == video) return;
    video = next;
    if (next) {
      _notices.add(
        CallNotice(
          '$peer đã chuyển sang gọi video. Bấm Camera để bật hình của bạn.',
          info: true,
        ),
      );
    } else {
      _notices.add(CallNotice('$peer đã chuyển sang gọi thoại', info: true));
      if (camOn) unawaited(_setCamera(false));
    }
  }

  void toggleMic() {
    micOn = !micOn;
    _media?.setMic(micOn);
    _sendMediaState();
    notifyListeners();
  }

  Future<void> toggleCamera() => _setCamera(!camOn);

  /// Chuyển giữa gọi thoại và gọi video cho cả hai bên, không phải gọi lại.
  Future<void> toggleVideoMode() => _setCamera(!video, mode: !video);

  Future<void> _setCamera(bool on, {bool? mode}) async {
    final media = _media;
    if (media == null) return;
    if (on != camOn) {
      try {
        await media.setCamera(on);
      } on MediaException catch (e) {
        if (_media == media) {
          _notices.add(CallNotice(e.message, sticky: true));
        }
        return;
      }
      if (_media != media) return;
      camOn = on;
      if (on && weakNetwork) unawaited(media.setLowQuality(true));
    }
    if (mode != null && mode != video) {
      video = mode;
      _modeVersion++;
    }
    _sendMediaState();
    notifyListeners();
  }

  void _reset() {
    _session++;
    micOn = true;
    peerMicOn = true;
    weakNetwork = false;
    _goodSamples = 0;
    _modeVersion = 0;
  }

  void _finish(String? notice) {
    if (phase == CallPhase.idle) return;
    _session++;
    for (final t in [
      _ringTimer,
      _statsTimer,
      _connectTimer,
      _reconnectTimer,
      _restartTimer,
    ]) {
      t?.cancel();
    }
    final media = _media;
    _media = null;
    phase = CallPhase.idle;
    notifyListeners();
    if (notice != null) _notify(notice);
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
