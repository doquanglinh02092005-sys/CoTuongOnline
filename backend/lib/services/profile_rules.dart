/// Field rules shared by registration (MC-7, MC-49) and profile editing (MC-65).
class ProfileRules {
  static const int maxFullNameLength = 100;
  static const Set<String> genders = {'male', 'female', 'other'};

  static final RegExp _phone = RegExp(r'^\+?[0-9]{9,15}$');
  static final RegExp _date = RegExp(r'^([0-9]{4})-([0-9]{2})-([0-9]{2})$');

  const ProfileRules._();

  static String? checkFullName(String fullName) {
    if (fullName.isEmpty) {
      return 'Họ tên không được để trống.';
    }
    if (fullName.runes.length > maxFullNameLength) {
      return 'Họ tên tối đa $maxFullNameLength ký tự.';
    }
    return null;
  }

  /// Returns the phone without separators, or null when [raw] is blank.
  static String? normalizePhone(String? raw, Map<String, String> errors) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) {
      return null;
    }
    final phone = trimmed.replaceAll(RegExp(r'[ .\-]'), '');
    if (!_phone.hasMatch(phone)) {
      errors['phone'] = 'Số điện thoại gồm 9–15 chữ số, có thể bắt đầu bằng +.';
      return null;
    }
    return phone;
  }

  static String? normalizeBirthDate(
    String? raw,
    DateTime now,
    Map<String, String> errors,
  ) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) {
      return null;
    }
    final match = _date.firstMatch(trimmed);
    if (match == null) {
      errors['birthDate'] = 'Ngày sinh không hợp lệ.';
      return null;
    }
    final year = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    final day = int.parse(match.group(3)!);
    final date = DateTime.utc(year, month, day);
    if (year < 1900 || date.month != month || date.day != day) {
      errors['birthDate'] = 'Ngày sinh không hợp lệ.';
      return null;
    }
    // "Today" in Vietnam (UTC+7).
    final local = now.toUtc().add(const Duration(hours: 7));
    final today = DateTime.utc(local.year, local.month, local.day);
    if (date.isAfter(today)) {
      errors['birthDate'] = 'Ngày sinh không được ở tương lai.';
      return null;
    }
    return trimmed;
  }

  static String? normalizeGender(String? raw, Map<String, String> errors) {
    final gender = raw?.trim().toLowerCase() ?? '';
    if (gender.isEmpty) {
      return null;
    }
    if (!genders.contains(gender)) {
      errors['gender'] = 'Giới tính không hợp lệ.';
      return null;
    }
    return gender;
  }
}
