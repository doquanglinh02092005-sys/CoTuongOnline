import 'package:shared_preferences/shared_preferences.dart';

import '../call/call_controller.dart';
import '../demo/demo_client.dart';
import '../demo/demo_server.dart';
import '../game/local_game_store.dart';
import 'app_config.dart';
import 'auth_api.dart';
import 'auth_session.dart';
import 'realtime_hub.dart';
import 'room_controller.dart';
import 'signalr_hub.dart';

/// Các dịch vụ dùng chung toàn app, tạo một lần khi khởi động.
class AppServices {
  static late AppServices instance;

  final SharedPreferences prefs;
  final AuthSession auth;
  final RealtimeHub hub;
  final RoomController room;
  final CallController call;

  /// Ván đã lưu và thống kê của người đang đăng nhập trên máy này.
  LocalGameStore get games => LocalGameStore(prefs, room.me);

  AppServices._(this.prefs, this.auth, this.hub, this.room, this.call);

  factory AppServices({
    required SharedPreferences prefs,
    required AuthApi api,
    required RealtimeHub Function(AuthSession auth) createHub,
    CallController Function(RoomController room)? createCall,
  }) {
    final auth = AuthSession(api, prefs);
    final hub = createHub(auth);
    final room = RoomController(hub, auth);
    final call = createCall?.call(room) ?? CallController(room);
    return AppServices._(prefs, auth, hub, room, call);
  }

  static Future<AppServices> create() async {
    final prefs = await SharedPreferences.getInstance();
    if (AppConfig.isDemo) {
      final server = DemoServer();
      DemoFriend(server);
      return AppServices(
        prefs: prefs,
        api: DemoAuthApi(server, prefs),
        createHub: (auth) => DemoHub(server, auth.validAccessToken),
      );
    }
    return AppServices(
      prefs: prefs,
      api: HttpAuthApi(AppConfig.apiUrl),
      createHub: (auth) => SignalRHub(
        url: '${AppConfig.apiUrl}${AppConfig.hubPath}',
        accessToken: auth.validAccessToken,
      ),
    );
  }

  void dispose() {
    call.dispose();
    room.dispose();
    auth.dispose();
  }
}
