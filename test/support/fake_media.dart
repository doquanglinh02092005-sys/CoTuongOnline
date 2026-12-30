import 'package:co_tuong/call/call_controller.dart';
import 'package:co_tuong/call/call_media.dart';
import 'package:co_tuong/services/room_controller.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

CallController fakeCall(RoomController room) =>
    CallController(room, createMedia: FakeMedia.new);

/// Micro/camera giả: kết nối xong ngay sau khi trao đổi SDP.
class FakeMedia implements CallMedia {
  static MediaException? denied;

  /// true: đường truyền chết hẳn, trao đổi SDP cũng không nối lại được.
  static bool frozen = false;
  static final opened = <FakeMedia>[];

  bool closed = false;
  bool weak = false;
  bool lowQuality = false;

  /// Thiết bị đã xin quyền ở mỗi lần mở: true là có xin cả camera.
  final asked = <bool>[];
  int restarts = 0;

  @override
  void Function(MediaLink link)? onLink;
  @override
  void Function(Map<String, dynamic> candidate)? onCandidate;
  @override
  void Function()? onStreams;
  @override
  RTCVideoRenderer? get local => null;
  @override
  RTCVideoRenderer? get remote => null;

  @override
  Future<void> open({required bool video}) async {
    asked.add(video);
    final error = denied;
    // Chỉ camera hỏng thì mở riêng micro vẫn được.
    if (error != null && (video || error.mic)) throw error;
    opened.add(this);
  }

  @override
  Future<Map<String, dynamic>> createOffer({bool restart = false}) async {
    if (restart) restarts++;
    return {'type': 'offer', 'sdp': 'x'};
  }

  void _connected() {
    if (!frozen) onLink?.call(MediaLink.connected);
  }

  @override
  Future<Map<String, dynamic>> acceptOffer(Map<String, dynamic> offer) async {
    _connected();
    return {'type': 'answer', 'sdp': 'y'};
  }

  @override
  Future<void> acceptAnswer(Map<String, dynamic> answer) async => _connected();

  @override
  Future<void> addCandidate(Map<String, dynamic> candidate) async {}
  @override
  void setMic(bool on) {}
  @override
  Future<void> setCamera(bool on) async {
    if (on && denied != null) throw denied!;
  }

  @override
  Future<bool> isWeak() async => weak;
  @override
  Future<void> setLowQuality(bool low) async => lowQuality = low;
  @override
  Future<void> close() async => closed = true;
}
