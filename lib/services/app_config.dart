/// Cấu hình kết nối, truyền lúc chạy bằng `--dart-define=API_URL=...`.
///
/// Để trống API_URL thì app chạy chế độ demo, không cần máy chủ.
abstract final class AppConfig {
  static const apiUrl = String.fromEnvironment('API_URL');

  static const hubPath = String.fromEnvironment(
    'HUB_PATH',
    defaultValue: '/hubs/game',
  );

  /// Máy chủ TURN (nếu có) giúp gọi video qua mạng chặn kết nối trực tiếp.
  static const turnUrl = String.fromEnvironment('TURN_URL');
  static const turnUser = String.fromEnvironment('TURN_USER');
  static const turnPassword = String.fromEnvironment('TURN_PASSWORD');

  static bool get isDemo => apiUrl.isEmpty;
}
