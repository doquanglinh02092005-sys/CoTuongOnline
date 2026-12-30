import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../services/app_config.dart';

enum MediaErrorKind { denied, notFound, busy, unknown }

/// Không mở được thiết bị; nói rõ là micro, camera hay cả hai.
class MediaException implements Exception {
  final MediaErrorKind kind;
  final bool mic;
  final bool camera;

  const MediaException(this.kind, {this.mic = false, this.camera = false});

  /// Micro vẫn dùng được nên còn gọi thoại được.
  bool get canVoice => camera && !mic;

  String get device => mic && camera
      ? 'Micro và Camera'
      : camera
      ? 'Camera'
      : 'Micro';

  /// Trình duyệt chỉ cho dùng micro, camera trên HTTPS hoặc localhost.
  static bool get _insecurePage =>
      kIsWeb &&
      Uri.base.scheme == 'http' &&
      !const {'localhost', '127.0.0.1'}.contains(Uri.base.host);

  String get message => switch (kind) {
    _ when _insecurePage =>
      '$device chỉ dùng được khi mở trang bằng địa chỉ https://.',
    MediaErrorKind.denied => '$device đang bị chặn. $_howToAllow',
    MediaErrorKind.notFound => 'Không tìm thấy $device trên thiết bị.',
    MediaErrorKind.busy => '$device đang được ứng dụng khác sử dụng.',
    MediaErrorKind.unknown => 'Không mở được $device, vui lòng thử lại.',
  };

  String get _howToAllow {
    if (kIsWeb) {
      return 'Để bật lại: bấm biểu tượng bên trái địa chỉ trang web, '
          'cho phép $device rồi gọi lại.';
    }
    return switch (defaultTargetPlatform) {
      TargetPlatform.macOS =>
        'Để bật lại: mở Cài đặt hệ thống > Quyền riêng tư & Bảo mật > '
            '$device, bật cho ứng dụng này rồi gọi lại.',
      TargetPlatform.windows =>
        'Để bật lại: mở Cài đặt > Quyền riêng tư & bảo mật > $device, '
            'bật quyền truy cập rồi gọi lại.',
      _ =>
        'Để bật lại: mở Cài đặt của máy, chọn ứng dụng này, '
            'cho phép $device rồi gọi lại.',
    };
  }
}

enum MediaLink { connecting, connected, interrupted, failed }

/// Phần âm thanh/hình ảnh của cuộc gọi, tách riêng để kiểm thử không cần
/// thiết bị thật.
abstract interface class CallMedia {
  void Function(MediaLink link)? onLink;
  void Function(Map<String, dynamic> candidate)? onCandidate;
  void Function()? onStreams;

  RTCVideoRenderer? get local;
  RTCVideoRenderer? get remote;

  /// Xin quyền và mở thiết bị. Ném [MediaException] nếu không được.
  Future<void> open({required bool video});
  Future<Map<String, dynamic>> createOffer({bool restart = false});
  Future<Map<String, dynamic>> acceptOffer(Map<String, dynamic> offer);
  Future<void> acceptAnswer(Map<String, dynamic> answer);
  Future<void> addCandidate(Map<String, dynamic> candidate);
  void setMic(bool on);
  Future<void> setCamera(bool on);

  /// true nếu mạng đang yếu, đo từ thống kê của kết nối.
  Future<bool> isWeak();

  /// Giảm hoặc trả lại chất lượng hình gửi đi.
  Future<void> setLowQuality(bool low);
  Future<void> close();
}

class WebRtcMedia implements CallMedia {
  @override
  void Function(MediaLink link)? onLink;
  @override
  void Function(Map<String, dynamic> candidate)? onCandidate;
  @override
  void Function()? onStreams;

  @override
  RTCVideoRenderer? local;
  @override
  RTCVideoRenderer? remote;

  RTCPeerConnection? _peer;
  MediaStream? _audio;
  MediaStream? _video;
  MediaStream? _remoteStream;
  RTCRtpSender? _videoSender;
  final _pending = <RTCIceCandidate>[];
  bool _hasRemote = false;
  bool _closed = false;
  int _lastLost = 0;
  int _lastReceived = 0;

  static Future<MediaStream> _request({
    required bool audio,
    required bool video,
  }) => navigator.mediaDevices.getUserMedia({
    'audio': audio,
    'video': video
        ? {
            'facingMode': 'user',
            'width': {'ideal': 640},
            'height': {'ideal': 480},
          }
        : false,
  });

  static MediaErrorKind _kindOf(Object error) {
    final text = '$error'.toLowerCase();
    if (text.contains('notallowed') ||
        text.contains('denied') ||
        text.contains('permission')) {
      return MediaErrorKind.denied;
    }
    if (text.contains('notfound')) return MediaErrorKind.notFound;
    if (text.contains('notreadable')) return MediaErrorKind.busy;
    return MediaErrorKind.unknown;
  }

  /// Thử riêng một thiết bị; null nếu mở được.
  static Future<MediaErrorKind?> _probe({required bool video}) async {
    try {
      await _stop(await _request(audio: !video, video: video));
      return null;
    } catch (e) {
      return _kindOf(e);
    }
  }

  static Future<MediaStream> _capture({
    required bool audio,
    required bool video,
  }) async {
    try {
      return await _request(audio: audio, video: video);
    } catch (e) {
      final kind = _kindOf(e);
      if (!audio || !video) {
        throw MediaException(kind, mic: audio, camera: video);
      }
      // Lỗi khi xin cả hai không cho biết thiết bị nào hỏng, nên thử từng cái.
      final mic = await _probe(video: false);
      final camera = await _probe(video: true);
      if (mic == null && camera == null) {
        throw const MediaException(
          MediaErrorKind.unknown,
          mic: true,
          camera: true,
        );
      }
      throw MediaException(
        mic ?? camera!,
        mic: mic != null,
        // Hai lỗi khác nhau thì báo lỗi micro trước vì thiếu micro là không
        // gọi được.
        camera: camera != null && (mic == null || mic == camera),
      );
    }
  }

  @override
  Future<void> open({required bool video}) async {
    // Xin micro và camera trong một lần để người dùng chỉ thấy một hộp thoại.
    final stream = await _capture(audio: true, video: video);
    if (_closed) {
      await _stop(stream);
      return;
    }
    _audio = stream;
    if (video) _video = stream;

    final localRenderer = RTCVideoRenderer();
    final remoteRenderer = RTCVideoRenderer();
    await localRenderer.initialize();
    await remoteRenderer.initialize();
    local = localRenderer;
    remote = remoteRenderer;
    if (video) localRenderer.srcObject = stream;

    final peer = await createPeerConnection({
      'sdpSemantics': 'unified-plan',
      'iceServers': [
        {'urls': 'stun:stun.l.google.com:19302'},
        if (AppConfig.turnUrl.isNotEmpty)
          {
            'urls': AppConfig.turnUrl,
            'username': AppConfig.turnUser,
            'credential': AppConfig.turnPassword,
          },
      ],
    });
    _peer = peer;

    peer.onIceCandidate = (c) {
      if (c.candidate != null) {
        onCandidate?.call(Map<String, dynamic>.from(c.toMap() as Map));
      }
    };
    peer.onIceConnectionState = (state) {
      final link = switch (state) {
        RTCIceConnectionState.RTCIceConnectionStateConnected ||
        RTCIceConnectionState.RTCIceConnectionStateCompleted =>
          MediaLink.connected,
        RTCIceConnectionState.RTCIceConnectionStateDisconnected =>
          MediaLink.interrupted,
        RTCIceConnectionState.RTCIceConnectionStateFailed => MediaLink.failed,
        RTCIceConnectionState.RTCIceConnectionStateChecking =>
          MediaLink.connecting,
        _ => null,
      };
      if (link != null) onLink?.call(link);
    };
    peer.onTrack = (event) => _onTrack(event.track);
  }

  Future<void> _onTrack(MediaStreamTrack track) async {
    final stream = _remoteStream ??= await createLocalMediaStream('remote');
    await stream.addTrack(track);
    remote?.srcObject = stream;
    onStreams?.call();
  }

  /// Luôn thương lượng cả tiếng lẫn hình, nên đổi thoại/video giữa cuộc gọi
  /// chỉ cần thay track mà không phải bắt tay lại.
  Future<void> _attachSenders(List<RTCRtpTransceiver> transceivers) async {
    for (final t in transceivers) {
      final kind = t.receiver.track?.kind;
      await t.setDirection(TransceiverDirection.SendRecv);
      if (kind == 'audio') {
        await t.sender.replaceTrack(_audio!.getAudioTracks().first);
      } else if (kind == 'video') {
        _videoSender = t.sender;
        final track = _video?.getVideoTracks().firstOrNull;
        if (track != null) await t.sender.replaceTrack(track);
      }
    }
  }

  @override
  Future<Map<String, dynamic>> createOffer({bool restart = false}) async {
    final peer = _peer!;
    if (_videoSender == null) {
      for (final kind in [
        RTCRtpMediaType.RTCRtpMediaTypeAudio,
        RTCRtpMediaType.RTCRtpMediaTypeVideo,
      ]) {
        await peer.addTransceiver(
          kind: kind,
          init: RTCRtpTransceiverInit(direction: TransceiverDirection.SendRecv),
        );
      }
      await _attachSenders(await peer.getTransceivers());
    }
    final offer = await peer.createOffer(restart ? {'iceRestart': true} : {});
    await peer.setLocalDescription(offer);
    return Map<String, dynamic>.from(offer.toMap() as Map);
  }

  Future<void> _setRemote(Map<String, dynamic> sdp) async {
    await _peer!.setRemoteDescription(
      RTCSessionDescription(sdp['sdp'] as String, sdp['type'] as String),
    );
    _hasRemote = true;
    for (final c in _pending) {
      await _peer!.addCandidate(c);
    }
    _pending.clear();
  }

  @override
  Future<Map<String, dynamic>> acceptOffer(Map<String, dynamic> offer) async {
    final peer = _peer!;
    await _setRemote(offer);
    if (_videoSender == null) {
      await _attachSenders(await peer.getTransceivers());
    }
    final answer = await peer.createAnswer();
    await peer.setLocalDescription(answer);
    return Map<String, dynamic>.from(answer.toMap() as Map);
  }

  @override
  Future<void> acceptAnswer(Map<String, dynamic> answer) => _setRemote(answer);

  @override
  Future<void> addCandidate(Map<String, dynamic> json) async {
    final candidate = RTCIceCandidate(
      json['candidate'] as String?,
      json['sdpMid'] as String?,
      (json['sdpMLineIndex'] as num?)?.toInt(),
    );
    if (_hasRemote) {
      await _peer!.addCandidate(candidate);
    } else {
      _pending.add(candidate);
    }
  }

  @override
  void setMic(bool on) {
    for (final t in _audio?.getAudioTracks() ?? const <MediaStreamTrack>[]) {
      t.enabled = on;
    }
  }

  /// Tắt camera thì dừng hẳn thiết bị để đèn camera cũng tắt.
  @override
  Future<void> setCamera(bool on) async {
    if (on) {
      if (_video?.getVideoTracks().isNotEmpty ?? false) return;
      final stream = await _capture(audio: false, video: true);
      if (_closed) {
        await _stop(stream);
        return;
      }
      _video = stream;
      await _videoSender?.replaceTrack(stream.getVideoTracks().first);
      local?.srcObject = stream;
    } else {
      final stream = _video;
      if (stream == null) return;
      _video = null;
      await _videoSender?.replaceTrack(null);
      for (final t in stream.getVideoTracks().toList()) {
        await t.stop();
        await stream.removeTrack(t);
      }
      local?.srcObject = null;
    }
    onStreams?.call();
  }

  @override
  Future<bool> isWeak() async {
    final peer = _peer;
    if (peer == null) return false;
    var lost = 0;
    var received = 0;
    var rtt = 0.0;
    var peerLoss = 0.0;
    for (final report in await peer.getStats()) {
      final v = report.values;
      double number(String key) => double.tryParse('${v[key] ?? 0}') ?? 0;
      if (report.type == 'inbound-rtp') {
        lost += number('packetsLost').round();
        received += number('packetsReceived').round();
      } else if (report.type == 'remote-inbound-rtp') {
        // Bên kia báo lại tỉ lệ gói của mình bị mất trên đường gửi.
        final value = number('fractionLost');
        if (value > peerLoss) peerLoss = value;
      } else if (report.type == 'candidate-pair' && v['state'] == 'succeeded') {
        final value = number('currentRoundTripTime');
        if (value > rtt) rtt = value;
      }
    }
    final newLost = lost - _lastLost;
    final newReceived = received - _lastReceived;
    _lastLost = lost;
    _lastReceived = received;
    final total = newLost + newReceived;
    return rtt > 0.4 ||
        peerLoss > 0.08 ||
        (total > 20 && newLost / total > 0.08);
  }

  @override
  Future<void> setLowQuality(bool low) async {
    final sender = _videoSender;
    if (sender == null) return;
    final parameters = sender.parameters;
    for (final e in parameters.encodings ?? const <RTCRtpEncoding>[]) {
      e.maxBitrate = low ? 150000 : 1200000;
      e.maxFramerate = low ? 12 : 30;
      e.scaleResolutionDownBy = low ? 2.0 : 1.0;
    }
    try {
      await sender.setParameters(parameters);
    } catch (e) {
      debugPrint('Không đổi được chất lượng hình: $e');
    }
  }

  static Future<void> _stop(MediaStream? stream) async {
    if (stream == null) return;
    for (final t in stream.getTracks()) {
      await t.stop();
    }
    await stream.dispose();
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    onLink = null;
    onCandidate = null;
    onStreams = null;
    final localRenderer = local;
    final remoteRenderer = remote;
    local = null;
    remote = null;
    localRenderer?.srcObject = null;
    remoteRenderer?.srcObject = null;
    await _peer?.close();
    if (!identical(_video, _audio)) await _stop(_video);
    await _stop(_audio);
    await localRenderer?.dispose();
    await remoteRenderer?.dispose();
  }
}
