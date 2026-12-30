import 'package:co_tuong/models/room.dart';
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
    a.call.notices.listen((n) => noticesA.add(n.text));
    b.call.notices.listen((n) => noticesB.add(n.text));
    await settle();
    await a.room.createRoom(const RoomOptions());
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

  test('chặn cả micro và camera: nói rõ thiết bị và cách bật lại', () async {
    FakeMedia.denied = const MediaException(
      MediaErrorKind.denied,
      mic: true,
      camera: true,
    );
    final notices = <CallNotice>[];
    a.call.notices.listen(notices.add);
    await a.call.call(withVideo: true);
    await settle();
    expect(a.call.phase, CallPhase.idle);
    expect(b.call.phase, CallPhase.idle);
    expect(notices.last.text, contains('Micro và Camera đang bị chặn'));
    expect(notices.last.text, contains('Để bật lại'));
    expect(notices.last.offerVoice, isFalse);
  });

  test('không có camera: người gọi được mời gọi thoại', () async {
    FakeMedia.denied = const MediaException(
      MediaErrorKind.notFound,
      camera: true,
    );
    final notices = <CallNotice>[];
    a.call.notices.listen(notices.add);
    await a.call.call(withVideo: true);
    await settle();
    expect(notices.last.text, contains('Không tìm thấy Camera'));
    expect(notices.last.offerVoice, isTrue);

    await a.call.call(withVideo: false);
    await settle();
    expect(a.call.phase, CallPhase.ringing);
    expect(FakeMedia.opened.last.asked, [false]);
  });

  test('không có camera: người nhận vẫn nghe máy được', () async {
    await a.call.call(withVideo: true);
    await settle();
    FakeMedia.denied = const MediaException(
      MediaErrorKind.denied,
      camera: true,
    );
    await b.call.accept();
    await settle();
    expect(b.call.phase, CallPhase.connected);
    expect(b.call.camOn, isFalse);
    expect(a.call.peerCamOn, isFalse);
    expect(noticesB.last, contains('Camera đang bị chặn'));
  });

  test('bên nhận chỉ mở thiết bị sau khi bấm chấp nhận', () async {
    await a.call.call(withVideo: true);
    await settle();
    expect(b.call.phase, CallPhase.incoming);
    expect(FakeMedia.opened, hasLength(1));
  });

  test('đổi thoại/video cho cả hai máy, không tự bật camera bên kia', () async {
    await connect();
    await a.call.toggleVideoMode();
    await settle();
    expect(a.call.video, isFalse);
    expect(b.call.video, isFalse);
    expect(b.call.camOn, isFalse);

    await b.call.toggleVideoMode();
    await settle();
    expect(a.call.video, isTrue);
    expect(b.call.camOn, isTrue);
    expect(a.call.camOn, isFalse);
    expect(a.call.peerCamOn, isTrue);
    expect(FakeMedia.opened, hasLength(2));
    expect(a.call.phase, CallPhase.connected);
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
