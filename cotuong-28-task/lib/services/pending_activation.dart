import 'package:shared_preferences/shared_preferences.dart';

/// Email đang chờ nhập mã OTP, để tải lại trang không phải đăng ký lại.
abstract final class PendingActivation {
  static const _key = 'pending_activation_email';

  static String? read(SharedPreferences prefs) => prefs.getString(_key);

  static Future<void> save(SharedPreferences prefs, String email) =>
      prefs.setString(_key, email);

  static Future<void> clear(SharedPreferences prefs) => prefs.remove(_key);
}
