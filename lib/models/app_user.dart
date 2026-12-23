class AppUser {
  final String username;
  final String fullName;
  final String email;

  /// Ảnh đại diện dạng base64, null nếu dùng ảnh mặc định.
  final String? avatar;

  const AppUser({
    required this.username,
    this.fullName = '',
    this.email = '',
    this.avatar,
  });

  factory AppUser.fromJson(Map<String, dynamic> json) => AppUser(
    username: json['username'] as String,
    fullName: json['fullName'] as String? ?? '',
    email: json['email'] as String? ?? '',
    avatar: json['avatar'] as String?,
  );

  Map<String, dynamic> toJson() => {
    'username': username,
    'fullName': fullName,
    'email': email,
    'avatar': avatar,
  };
}
