import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'user_avatar.dart';

/// Có đúng là ảnh JPG, PNG hoặc WebP không, xét theo nội dung tệp.
bool isAvatarFormat(Uint8List bytes) {
  bool at(int offset, List<int> magic) =>
      bytes.length >= offset + magic.length &&
      [for (var i = 0; i < magic.length; i++) i]
          .every((i) => bytes[offset + i] == magic[i]);
  return at(0, const [0xFF, 0xD8, 0xFF]) ||
      at(0, const [0x89, 0x50, 0x4E, 0x47]) ||
      (at(0, ascii.encode('RIFF')) && at(8, ascii.encode('WEBP')));
}

/// Cắt phần giữa thành ảnh vuông 256x256 để không bị méo và nhẹ khi gửi đi.
Future<Uint8List> squareAvatar(Uint8List bytes) async {
  const size = 256.0;
  final codec = await ui.instantiateImageCodec(bytes);
  final image = (await codec.getNextFrame()).image;
  final side = image.width < image.height ? image.width : image.height;
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawImageRect(
    image,
    Rect.fromCenter(
      center: Offset(image.width / 2, image.height / 2),
      width: side.toDouble(),
      height: side.toDouble(),
    ),
    const Rect.fromLTWH(0, 0, size, size),
    Paint()..filterQuality = FilterQuality.medium,
  );
  final square = await recorder.endRecording().toImage(256, 256);
  final data = await square.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  square.dispose();
  codec.dispose();
  return data!.buffer.asUint8List();
}

/// Chọn ảnh đại diện (không bắt buộc) và xem trước ảnh mặc định theo tên.
class AvatarPicker extends StatelessWidget {
  static const _maxBytes = 2 * 1024 * 1024;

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
      final file = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.length > _maxBytes) {
        onError('Ảnh quá lớn, vui lòng chọn ảnh tối đa 2 MB.');
        return;
      }
      if (!isAvatarFormat(bytes)) {
        onError('Chỉ nhận ảnh JPG, PNG hoặc WebP.');
        return;
      }
      onChanged(base64Encode(await squareAvatar(bytes)));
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
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.gold, width: 1.5),
            ),
            child: UserAvatar(
              name: name.text,
              image: value,
              radius: 34,
              square: true,
            ),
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
                    ? 'Đang dùng ảnh mặc định · JPG, PNG, WebP tối đa 2 MB'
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
                      child: const Text('Bỏ ảnh'),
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
