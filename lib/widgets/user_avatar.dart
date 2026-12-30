import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../models/app_user.dart';
import '../theme/app_theme.dart';

/// Chữ cái đầu của tên; dùng characters để không cắt đôi emoji.
String initialOf(String name) {
  final text = name.trim();
  return text.isEmpty ? '?' : text.characters.first.toUpperCase();
}

/// Ảnh đại diện; không có ảnh thì hiện chữ cái đầu trên nền vàng.
class UserAvatar extends StatelessWidget {
  final String name;

  /// Dạng base64 hoặc địa chỉ http.
  final String? image;
  final double radius;
  final Color background;
  final Color foreground;

  /// Ảnh vuông bo góc thay vì hình tròn.
  final bool square;

  const UserAvatar({
    super.key,
    required this.name,
    this.image,
    this.radius = 24,
    this.background = AppTheme.gold,
    this.foreground = AppTheme.background,
    this.square = false,
  });

  @override
  Widget build(BuildContext context) {
    final image = this.image;
    final ImageProvider? picture = switch (image) {
      null => null,
      _ when isAvatarUrl(image) => NetworkImage(image),
      _ => MemoryImage(base64Decode(image)),
    };
    if (square) {
      final initial = Center(
        child: Text(
          initialOf(name),
          style: TextStyle(
            fontSize: radius * 0.95,
            fontWeight: FontWeight.bold,
            color: foreground,
          ),
        ),
      );
      return Container(
        width: radius * 2,
        height: radius * 2,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(10),
        ),
        child: picture == null
            ? initial
            : Image(
                image: picture,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => initial,
              ),
      );
    }
    return CircleAvatar(
      radius: radius,
      backgroundColor: background,
      foregroundColor: foreground,
      foregroundImage: picture,
      // Không tải được ảnh thì hiện chữ cái đầu.
      onForegroundImageError: image == null ? null : (_, _) {},
      child: Text(
        initialOf(name),
        style: TextStyle(fontSize: radius * 0.95, fontWeight: FontWeight.bold),
      ),
    );
  }
}
