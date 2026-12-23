import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Chữ cái đầu của tên; dùng characters để không cắt đôi emoji.
String initialOf(String name) {
  final text = name.trim();
  return text.isEmpty ? '?' : text.characters.first.toUpperCase();
}

/// Ảnh đại diện; không có ảnh thì hiện chữ cái đầu trên nền vàng.
class UserAvatar extends StatelessWidget {
  final String name;
  final String? image;
  final double radius;
  final Color background;
  final Color foreground;

  const UserAvatar({
    super.key,
    required this.name,
    this.image,
    this.radius = 24,
    this.background = AppTheme.gold,
    this.foreground = AppTheme.background,
  });

  @override
  Widget build(BuildContext context) {
    final image = this.image;
    return CircleAvatar(
      radius: radius,
      backgroundColor: background,
      foregroundColor: foreground,
      foregroundImage: image == null ? null : MemoryImage(base64Decode(image)),
      child: Text(
        initialOf(name),
        style: TextStyle(fontSize: radius * 0.95, fontWeight: FontWeight.bold),
      ),
    );
  }
}
