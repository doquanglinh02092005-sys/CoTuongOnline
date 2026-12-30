/// Ngày không kèm giờ, dạng yyyy-MM-dd, để không bị lệch ngày theo múi giờ.
String? dateToJson(DateTime? date) => date?.toIso8601String().substring(0, 10);

bool isAvatarUrl(String? avatar) => avatar?.startsWith('http') ?? false;

class AppUser {
  final String username;
  final String fullName;
  final String email;
  final String phone;
  final DateTime? birthDate;

  /// 'male', 'female', 'other' hoặc null nếu chưa chọn.
  final String? gender;

  /// Ảnh đại diện: base64 hoặc địa chỉ http, null nếu dùng ảnh mặc định.
  final String? avatar;

  const AppUser({
    required this.username,
    this.fullName = '',
    this.email = '',
    this.phone = '',
    this.birthDate,
    this.gender,
    this.avatar,
  });

  factory AppUser.fromJson(Map<String, dynamic> json) => AppUser(
    username: json['username'] as String,
    fullName: json['fullName'] as String? ?? '',
    email: json['email'] as String? ?? '',
    phone: json['phone'] as String? ?? '',
    gender: json['gender'] as String?,
    birthDate: DateTime.tryParse(json['birthDate'] as String? ?? ''),
    avatar: json['avatar'] as String?,
  );

  Map<String, dynamic> toJson() => {
    'username': username,
    'fullName': fullName,
    'email': email,
    'phone': phone,
    'birthDate': dateToJson(birthDate),
    'gender': gender,
    'avatar': avatar,
  };
}
