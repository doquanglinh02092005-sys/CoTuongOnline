import 'package:co_tuong/call/call_controller.dart';
import 'package:co_tuong/call/call_media.dart';
import 'package:co_tuong/services/room_controller.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

CallController fakeCall(RoomController room) =>
    CallController(room, createMedia: FakeMedia.new);

/// Micro/camera giả: kết nối xong ngay sau khi trao đổi SDP.
class FakeMedia implements CallMedia {
  static MediaException? denied;
  static final opened = <FakeMedia>[];

  bool closed = false;
  bool weak = false;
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
    if (denied != null) throw denied!;
    opened.add(this);
  }

  @override
  Future<Map<String, dynamic>> createOffer({bool restart = false}) async {
    if (restart) restarts++;
    return {'type': 'offer', 'sdp': 'x'};
  }

  @override
  Future<Map<String, dynamic>> acceptOffer(Map<String, dynamic> offer) async {
    onLink?.call(MediaLink.connected);
    return {'type': 'answer', 'sdp': 'y'};
  }

  @override
  Future<void> acceptAnswer(Map<String, dynamic> answer) async =>
      onLink?.call(MediaLink.connected);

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
  Future<void> close() async => closed = true;
}
