/// Quy tắc của các ô nhập tài khoản, giống máy chủ (RegistrationService).
/// Mỗi hàm trả câu báo lỗi, hoặc null nếu hợp lệ.
library;

final _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
final _username = RegExp(r'^[A-Za-z0-9_]{6,30}$');
final _passwordParts = [
  RegExp(r'\p{Lu}', unicode: true),
  RegExp(r'\p{Ll}', unicode: true),
  RegExp(r'[0-9]'),
  RegExp(r'[^\p{L}\p{N}\s]', unicode: true),
];

String? validateFullName(String? value) =>
    (value ?? '').trim().isEmpty ? 'Vui lòng nhập họ tên.' : null;

String? validateEmail(String? value) =>
    _email.hasMatch(value?.trim() ?? '') ? null : 'Email không đúng định dạng.';

String? validateUsername(String? value) =>
    _username.hasMatch(value?.trim() ?? '')
    ? null
    : 'Tên đăng nhập gồm 6–30 ký tự, chỉ dùng chữ, số và dấu gạch dưới.';

String? validateNewPassword(String? value) {
  final text = value ?? '';
  final valid =
      text.length >= 8 &&
      text.length <= 64 &&
      _passwordParts.every((part) => part.hasMatch(text));
  return valid
      ? null
      : 'Mật khẩu cần 8–64 ký tự, gồm chữ hoa, chữ thường, số và ký tự '
            'đặc biệt.';
}

String? validateConfirmPassword(String? value, String password) {
  if (value == null || value.isEmpty) return 'Vui lòng xác nhận mật khẩu.';
  return value == password ? null : 'Mật khẩu xác nhận không khớp.';
}
