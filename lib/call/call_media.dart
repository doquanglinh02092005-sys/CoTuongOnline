import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../services/app_config.dart';

enum MediaErrorKind { denied, notFound, busy, unknown }

class MediaException implements Exception {
  final MediaErrorKind kind;
  final bool video;

  const MediaException(this.kind, {required this.video});

  String get message {
    final device = video ? 'Camera/Micro' : 'Micro';
    return switch (kind) {
      MediaErrorKind.denied =>
        'Bạn đã từ chối quyền $device. Hãy mở cài đặt quyền của trình duyệt '
            'hoặc thiết bị, cho phép CoTuong rồi gọi lại.',
      MediaErrorKind.notFound => 'Không tìm thấy $device trên thiết bị.',
      MediaErrorKind.busy => '$device đang được ứng dụng khác sử dụng.',
      MediaErrorKind.unknown => 'Không mở được $device, vui lòng thử lại.',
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

  static Future<MediaStream> _capture({
    required bool audio,
    required bool video,
  }) async {
    try {
      return await navigator.mediaDevices.getUserMedia({
        'audio': audio,
        'video': video
            ? {
                'facingMode': 'user',
                'width': {'ideal': 640},
                'height': {'ideal': 480},
              }
            : false,
      });
    } catch (e) {
      final text = '$e'.toLowerCase();
      final kind =
          text.contains('notallowed') ||
              text.contains('denied') ||
              text.contains('permission')
          ? MediaErrorKind.denied
          : text.contains('notfound')
          ? MediaErrorKind.notFound
          : text.contains('notreadable')
          ? MediaErrorKind.busy
          : MediaErrorKind.unknown;
      throw MediaException(kind, video: video);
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
    for (final report in await peer.getStats()) {
      final v = report.values;
      double number(String key) => double.tryParse('${v[key] ?? 0}') ?? 0;
      if (report.type == 'inbound-rtp') {
        lost += number('packetsLost').round();
        received += number('packetsReceived').round();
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
    return rtt > 0.4 || (total > 20 && newLost / total > 0.08);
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
