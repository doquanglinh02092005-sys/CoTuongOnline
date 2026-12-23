import 'package:co_tuong/call/call_controller.dart';
import 'package:co_tuong/call/call_media.dart';
import 'package:co_tuong/demo/demo_client.dart';
import 'package:co_tuong/demo/demo_server.dart';
import 'package:co_tuong/services/app_services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_media.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppServices a;
  late AppServices b;
  late List<String> noticesA;
  late List<String> noticesB;

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 30));

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FakeMedia.denied = null;
    FakeMedia.opened.clear();
    final server = DemoServer();
    Future<AppServices> client(String name) async {
      final s = AppServices(
        prefs: await SharedPreferences.getInstance(),
        api: DemoAuthApi(server),
        createHub: (auth) => DemoHub(server, auth.validAccessToken),
        createCall: fakeCall,
      );
      await s.auth.login(name, '123456', remember: false);
      return s;
    }

    a = await client('linh');
    b = await client('banbe');
    noticesA = [];
    noticesB = [];
    a.call.notices.listen(noticesA.add);
    b.call.notices.listen(noticesB.add);
    await settle();
    await a.room.createRoom(10);
    await b.room.joinRoom(a.room.room!.code);
  });

  tearDown(() {
    a.dispose();
    b.dispose();
  });

  Future<void> connect() async {
    await a.call.call(withVideo: true);
    await settle();
    expect(a.call.phase, CallPhase.ringing);
    expect(b.call.phase, CallPhase.incoming);
    await b.call.accept();
    await settle();
    expect(a.call.phase, CallPhase.connected);
    expect(b.call.phase, CallPhase.connected);
  }

  test('gọi, chấp nhận, bật tắt mic/cam, đổi thoại, kết thúc', () async {
    await connect();
    a.call.toggleMic();
    await a.call.toggleCamera();
    await settle();
    expect(b.call.peerMicOn, isFalse);
    expect(b.call.peerCamOn, isFalse);

    await b.call.toggleVideoMode();
    await settle();
    expect(b.call.video, isFalse);
    expect(a.call.peerCamOn, isFalse);

    a.call.hangUp();
    await settle();
    expect(b.call.phase, CallPhase.idle);
    expect(noticesB.last, 'linh đã kết thúc cuộc gọi');
    expect(FakeMedia.opened.every((m) => m.closed), isTrue);
  });

  test('từ chối cuộc gọi', () async {
    await a.call.call(withVideo: false);
    await settle();
    b.call.reject();
    await settle();
    expect(a.call.phase, CallPhase.idle);
    expect(noticesA.last, 'banbe đã từ chối cuộc gọi');
  });

  test('không cho quyền micro/camera thì báo lỗi rõ ràng', () async {
    FakeMedia.denied = const MediaException(MediaErrorKind.denied, video: true);
    await a.call.call(withVideo: true);
    await settle();
    expect(a.call.phase, CallPhase.idle);
    expect(b.call.phase, CallPhase.idle);
    expect(noticesA.last, contains('từ chối quyền Camera/Micro'));
  });

  test('mất kết nối thì người gọi khởi động lại ICE', () async {
    await connect();
    final caller = FakeMedia.opened.first;
    caller.onLink!(MediaLink.interrupted);
    expect(a.call.phase, CallPhase.reconnecting);
    await settle();
    expect(caller.restarts, 1);
    expect(a.call.phase, CallPhase.connected);
  });

  test('đối thủ F5 giữa cuộc gọi thì bên này kết thúc ngay', () async {
    await connect();
    await b.room.hub.invoke('SendCallSignal', ['restart', <String, dynamic>{}]);
    await a.room.hub.invoke('SendCallSignal', ['end', <String, dynamic>{}]);
    await settle();
    expect(b.call.phase, CallPhase.idle);
    FakeMedia.opened.first.onLink!(MediaLink.interrupted);
    await settle();
    expect(a.call.phase, CallPhase.idle);
  });

  test('đối thủ rời phòng thì cuộc gọi kết thúc', () async {
    await connect();
    await b.room.leaveRoom();
    await settle();
    expect(a.call.phase, CallPhase.idle);
  });
}
