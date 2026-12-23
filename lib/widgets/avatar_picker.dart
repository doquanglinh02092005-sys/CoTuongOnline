import 'dart:convert';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'user_avatar.dart';

/// Chọn ảnh đại diện (không bắt buộc) và xem trước ảnh mặc định theo tên.
class AvatarPicker extends StatelessWidget {
  static const _maxBytes = 1024 * 1024;

  final TextEditingController name;
  final String? value;
  final ValueChanged<String?> onChanged;
  final ValueChanged<String> onError;

  const AvatarPicker({
    super.key,
    required this.name,
    required this.value,
    required this.onChanged,
    required this.onError,
  });

  Future<void> _pick() async {
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 256,
        maxHeight: 256,
        imageQuality: 85,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.length > _maxBytes) {
        onError('Ảnh quá lớn, vui lòng chọn ảnh dưới 1 MB.');
        return;
      }
      onChanged(base64Encode(bytes));
    } catch (_) {
      onError('Không mở được ảnh, vui lòng thử ảnh khác.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        ListenableBuilder(
          listenable: name,
          builder: (context, _) => Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: AppTheme.gold, width: 1.5),
            ),
            child: UserAvatar(name: name.text, image: value, radius: 32),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Ảnh đại diện (tùy chọn)',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
              ),
              const SizedBox(height: 2),
              Text(
                value == null
                    ? 'Đang dùng ảnh mặc định'
                    : 'Đang dùng ảnh đã chọn',
                style: const TextStyle(color: AppTheme.muted, fontSize: 12),
              ),
              Wrap(
                children: [
                  TextButton.icon(
                    onPressed: _pick,
                    icon: const Icon(Icons.photo_library_outlined, size: 18),
                    label: Text(value == null ? 'Chọn ảnh' : 'Đổi ảnh'),
                  ),
                  if (value != null)
                    TextButton(
                      onPressed: () => onChanged(null),
                      child: const Text('Dùng mặc định'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
