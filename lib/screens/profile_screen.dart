import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/app_user.dart';
import '../services/app_services.dart';
import '../services/auth_api.dart';
import '../theme/app_theme.dart';
import '../widgets/avatar_picker.dart';
import '../widgets/birth_date_field.dart';
import '../widgets/user_avatar.dart';

/// Bỏ dấu cách, dấu chấm và đổi +84 thành 0.
String normalizePhone(String text) =>
    text.replaceAll(RegExp(r'[\s.-]'), '').replaceFirst(RegExp(r'^\+84'), '0');

/// Lỗi của số di động Việt Nam, null nếu hợp lệ. Được để trống.
String? validatePhone(String? value) {
  final phone = normalizePhone(value ?? '');
  if (phone.isEmpty || RegExp(r'^0[35789]\d{8}$').hasMatch(phone)) return null;
  return 'Số điện thoại gồm 10 số, bắt đầu bằng 03, 05, 07, 08 hoặc 09';
}

const genderLabels = {'male': 'Nam', 'female': 'Nữ', 'other': 'Khác'};

/// Xem hồ sơ và chỉnh sửa số điện thoại, ngày sinh, giới tính, ảnh đại diện.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final formKey = GlobalKey<FormState>();

  final username = TextEditingController();
  final phone = TextEditingController();
  final birthDate = TextEditingController();
  String? gender;
  String? avatar;

  bool editing = false;
  bool saving = false;

  // Lỗi máy chủ trả về cho từng trường, xóa khi người dùng sửa trường đó
  Map<String, String> serverErrors = {};

  AppUser get user =>
      AppServices.instance.auth.user ?? const AppUser(username: '');

  bool get changed =>
      normalizePhone(phone.text) != user.phone ||
      birthDate.text != _dateText(user.birthDate) ||
      gender != user.gender ||
      avatar != user.avatar;

  static String _dateText(DateTime? date) =>
      date == null ? '' : formatDate(date);

  @override
  void dispose() {
    username.dispose();
    phone.dispose();
    birthDate.dispose();
    super.dispose();
  }

  void showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void startEdit() {
    setState(() {
      username.text = user.username;
      phone.text = user.phone;
      birthDate.text = _dateText(user.birthDate);
      gender = user.gender;
      avatar = user.avatar;
      serverErrors = {};
      editing = true;
    });
  }

  // Thoát chế độ sửa, hỏi lại nếu có thay đổi chưa lưu
  Future<void> cancelEdit() async {
    if (saving) return;
    if (changed) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: AppTheme.surface,
          title: const Text('Bỏ thay đổi?'),
          content: const Text('Các thay đổi trong hồ sơ chưa được lưu.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Sửa tiếp'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Bỏ thay đổi'),
            ),
          ],
        ),
      );
      if (discard != true || !mounted) return;
    }
    setState(() => editing = false);
  }

  Future<void> save() async {
    if (saving || !formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    if (!changed) {
      setState(() => editing = false);
      return;
    }

    setState(() => saving = true);
    try {
      await AppServices.instance.auth.updateProfile(
        ProfileUpdate(
          phone: normalizePhone(phone.text),
          birthDate: parseDate(birthDate.text),
          gender: gender,
          avatar: avatar,
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => serverErrors = Map.of(e.fields));
      final shown = e.fields.keys.any(const ['phone', 'birthDate'].contains);
      if (!shown) showMessage(e.message);
      return;
    } finally {
      if (mounted) setState(() => saving = false);
    }

    if (!mounted) return;
    setState(() => editing = false);
    showMessage('Đã lưu hồ sơ.');
  }

  void onFieldChanged(String field) => setState(() {
    serverErrors.remove(field);
  });

  // ------------------------------------------------------------- Xem hồ sơ

  Widget statistic(String label, String value) {
    return Column(
      children: [
        Text(
          value,
          style: const TextStyle(
            fontSize: 25,
            fontWeight: FontWeight.bold,
            color: AppTheme.gold,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: const TextStyle(color: AppTheme.muted, fontSize: 12),
        ),
      ],
    );
  }

  Widget infoRow(IconData icon, String label, String value) {
    final empty = value.isEmpty;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          Icon(icon, size: 21, color: AppTheme.gold),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(color: AppTheme.muted, fontSize: 12),
                ),
                const SizedBox(height: 3),
                Text(
                  empty ? 'Chưa cập nhật' : value,
                  style: TextStyle(
                    fontSize: 15,
                    color: empty ? AppTheme.muted : null,
                    fontStyle: empty ? FontStyle.italic : null,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget details() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: AppTheme.gold, width: 1.5),
            ),
            child: UserAvatar(
              name: user.username,
              image: user.avatar,
              radius: 48,
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          user.username,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.bold,
            color: AppTheme.gold,
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Kỳ thủ CoTuong',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppTheme.muted),
        ),
        const SizedBox(height: 18),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            statistic('Trận đấu', '0'),
            statistic('Thắng', '0'),
            statistic('Thua', '0'),
          ],
        ),
        const SizedBox(height: 10),
        const Text(
          'Dữ liệu thống kê minh họa',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: AppTheme.muted),
        ),
        const SizedBox(height: 12),
        Divider(color: AppTheme.gold.withValues(alpha: 0.2)),
        infoRow(Icons.badge_outlined, 'Họ và tên', user.fullName),
        infoRow(Icons.email_outlined, 'Email', user.email),
        infoRow(Icons.phone_outlined, 'Số điện thoại', user.phone),
        infoRow(Icons.cake_outlined, 'Ngày sinh', _dateText(user.birthDate)),
        infoRow(Icons.wc, 'Giới tính', genderLabels[user.gender] ?? ''),
        const SizedBox(height: 18),
        ElevatedButton.icon(
          onPressed: startEdit,
          icon: const Icon(Icons.edit_outlined, size: 20),
          label: const Text(
            'CHỈNH SỬA HỒ SƠ',
            style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 1),
          ),
        ),
      ],
    );
  }

  // ------------------------------------------------------- Chỉnh sửa hồ sơ

  Widget label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 7),
    child: Text(
      text,
      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
    ),
  );

  Widget editForm() {
    return Form(
      key: formKey,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Chỉnh sửa hồ sơ',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.bold,
              color: AppTheme.gold,
            ),
          ),
          const SizedBox(height: 20),
          IgnorePointer(
            ignoring: saving,
            child: AvatarPicker(
              name: username,
              value: avatar,
              onChanged: (value) {
                if (mounted) setState(() => avatar = value);
              },
              onError: (message) {
                if (mounted) showMessage(message);
              },
            ),
          ),
          const SizedBox(height: 18),
          label('Số điện thoại'),
          TextFormField(
            controller: phone,
            enabled: !saving,
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.next,
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[\d+\s.-]')),
              LengthLimitingTextInputFormatter(16),
            ],
            validator: validatePhone,
            forceErrorText: serverErrors['phone'],
            onChanged: (_) => onFieldChanged('phone'),
            decoration: const InputDecoration(
              hintText: 'Ví dụ: 0912345678',
              errorMaxLines: 2,
              prefixIcon: Icon(Icons.phone_outlined, size: 21),
              contentPadding: EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 13,
              ),
            ),
          ),
          const SizedBox(height: 14),
          label('Ngày sinh'),
          BirthDateField(
            controller: birthDate,
            enabled: !saving,
            serverError: serverErrors['birthDate'],
            onChanged: () => onFieldChanged('birthDate'),
          ),
          const SizedBox(height: 14),
          label('Giới tính'),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              for (final MapEntry(:key, :value) in genderLabels.entries)
                ChoiceChip(
                  label: Text(value),
                  selected: gender == key,
                  // Bấm lại vào mục đang chọn để bỏ chọn.
                  onSelected: saving
                      ? null
                      : (on) => setState(() => gender = on ? key : null),
                ),
            ],
          ),
          const SizedBox(height: 24),
          ElevatedButton(
            onPressed: saving ? null : save,
            child: saving
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  )
                : const Text(
                    'LƯU THAY ĐỔI',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1,
                    ),
                  ),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: saving ? null : cancelEdit,
            child: const Text('Hủy'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Đang sửa thì nút Back quay về trang xem, không thoát hẳn.
    return PopScope(
      canPop: !editing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) cancelEdit();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('HỒ SƠ CÁ NHÂN')),
        body: GameBackground(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Container(
                width: 440,
                padding: const EdgeInsets.all(26),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: AppTheme.gold),
                ),
                child: editing ? editForm() : details(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
