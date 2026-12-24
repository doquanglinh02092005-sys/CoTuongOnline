import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Ngày dạng dd/mm/yyyy.
String formatDate(DateTime date) =>
    '${'${date.day}'.padLeft(2, '0')}/${'${date.month}'.padLeft(2, '0')}/'
    '${'${date.year}'.padLeft(4, '0')}';

/// Đọc dd/mm/yyyy, trả null nếu ngày không có thật (ví dụ 31/02/2005).
DateTime? parseDate(String text) {
  final match = RegExp(r'^(\d{2})/(\d{2})/(\d{4})$').firstMatch(text.trim());
  if (match == null) return null;
  final [day, month, year] = [
    for (var i = 1; i <= 3; i++) int.parse(match[i]!),
  ];
  final date = DateTime(year, month, day);
  return date.year == year && date.month == month && date.day == day
      ? date
      : null;
}

/// Lỗi của ô ngày sinh, null nếu hợp lệ. Được để trống.
String? validateBirthDate(String? value) {
  final text = (value ?? '').trim();
  if (text.isEmpty) return null;
  final date = parseDate(text);
  if (date == null) return 'Ngày sinh không hợp lệ (ngày/tháng/năm)';
  if (date.isAfter(DateTime.now())) return 'Ngày sinh không được ở tương lai';
  if (date.year < 1900) return 'Năm sinh phải từ 1900 trở đi';
  return null;
}

/// Ô ngày sinh: gõ số (tự thêm dấu /) hoặc bấm biểu tượng để chọn trên lịch.
class BirthDateField extends StatelessWidget {
  final TextEditingController controller;
  final bool enabled;
  final String? serverError;
  final VoidCallback? onChanged;

  const BirthDateField({
    super.key,
    required this.controller,
    this.enabled = true,
    this.serverError,
    this.onChanged,
  });

  Future<void> _openCalendar(BuildContext context) async {
    final now = DateTime.now();
    final valid = validateBirthDate(controller.text) == null;
    final current = valid ? parseDate(controller.text) : null;
    final picked = await showDatePicker(
      context: context,
      initialDate: current ?? DateTime(now.year - 20),
      firstDate: DateTime(1900),
      lastDate: now,
      initialEntryMode: DatePickerEntryMode.calendarOnly,
      // Chưa có ngày sinh thì chọn năm trước cho nhanh.
      initialDatePickerMode: current == null
          ? DatePickerMode.year
          : DatePickerMode.day,
      helpText: 'Chọn ngày sinh',
      cancelText: 'Hủy',
      confirmText: 'Chọn',
      builder: (context, child) => Localizations.override(
        context: context,
        delegates: const [_VietnameseCalendarDelegate()],
        child: child,
      ),
    );
    if (picked == null) return;
    controller.text = formatDate(picked);
    onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      enabled: enabled,
      keyboardType: TextInputType.number,
      inputFormatters: [_DateInputFormatter()],
      validator: validateBirthDate,
      forceErrorText: serverError,
      onChanged: (_) => onChanged?.call(),
      decoration: InputDecoration(
        hintText: 'ngày/tháng/năm',
        errorMaxLines: 2,
        prefixIcon: const Icon(Icons.cake_outlined, size: 21),
        suffixIcon: IconButton(
          tooltip: 'Chọn trên lịch',
          onPressed: enabled ? () => _openCalendar(context) : null,
          icon: const Icon(Icons.calendar_month_outlined, color: AppTheme.gold),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 13,
        ),
      ),
    );
  }
}

/// Chỉ nhận số và tự chèn dấu / thành dd/mm/yyyy.
class _DateInputFormatter extends TextInputFormatter {
  static final _notDigit = RegExp(r'\D');

  static String _slashed(String digits) => [
    for (var i = 0; i < digits.length; i++)
      i == 2 || i == 4 ? '/${digits[i]}' : digits[i],
  ].join();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    String cut(String s) => s.length > 8 ? s.substring(0, 8) : s;
    final text = newValue.text;
    final digits = cut(text.replaceAll(_notDigit, ''));

    // Giữ con trỏ đúng chỗ khi sửa ở giữa.
    final cursor = newValue.selection.end.clamp(0, text.length);
    final before = cut(text.substring(0, cursor).replaceAll(_notDigit, ''));
    return TextEditingValue(
      text: _slashed(digits),
      selection: TextSelection.collapsed(offset: _slashed(before).length),
    );
  }
}

/// Chữ tiếng Việt cho lịch; phần còn lại của app không cần gói ngôn ngữ.
class _VietnameseCalendar extends DefaultMaterialLocalizations {
  const _VietnameseCalendar();

  @override
  int get firstDayOfWeekIndex => 1;

  @override
  List<String> get narrowWeekdays => const [
    'CN',
    'T2',
    'T3',
    'T4',
    'T5',
    'T6',
    'T7',
  ];

  @override
  String formatMonthYear(DateTime date) => 'Tháng ${date.month}, ${date.year}';

  @override
  String formatMediumDate(DateTime date) => formatDate(date);

  @override
  String formatFullDate(DateTime date) =>
      'Ngày ${date.day} tháng ${date.month} năm ${date.year}';

  @override
  String get previousMonthTooltip => 'Tháng trước';

  @override
  String get nextMonthTooltip => 'Tháng sau';

  @override
  String get selectYearSemanticsLabel => 'Chọn năm';

  @override
  String get currentDateLabel => 'Hôm nay';
}

class _VietnameseCalendarDelegate
    extends LocalizationsDelegate<MaterialLocalizations> {
  const _VietnameseCalendarDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<MaterialLocalizations> load(Locale locale) =>
      SynchronousFuture(const _VietnameseCalendar());

  @override
  bool shouldReload(_VietnameseCalendarDelegate old) => false;
}
