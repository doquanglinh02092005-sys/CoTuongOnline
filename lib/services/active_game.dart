import 'package:shared_preferences/shared_preferences.dart';

/// Ván online đang chơi, để tải lại trang (F5) thì quay về đúng ván đó. Nhớ
/// tới khi người chơi đã thấy kết quả hoặc rời phòng.
abstract final class ActiveGame {
  static const _key = 'active_online_game';

  static String? read(SharedPreferences prefs) => prefs.getString(_key);

  static Future<void> save(SharedPreferences prefs, String gameId) =>
      prefs.setString(_key, gameId);

  static Future<void> clear(SharedPreferences prefs) => prefs.remove(_key);
}
