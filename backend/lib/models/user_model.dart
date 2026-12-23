enum UserStatus {
  deactive,
  active;

  String get value => name;

  static UserStatus fromValue(String value) {
    return switch (value) {
      'deactive' => UserStatus.deactive,
      'active' => UserStatus.active,
      _ => throw ArgumentError.value(value, 'value', 'Invalid UserStatus'),
    };
  }
}

class UserModel {
  final String id;
  final String username;
  final String email;
  final String passwordHash;
  final UserStatus status;
  final DateTime createdAt;
  final DateTime? activatedAt;
  final DateTime updatedAt;

  const UserModel({
    required this.id,
    required this.username,
    required this.email,
    required this.passwordHash,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.activatedAt,
  });

  bool get isActive => status == UserStatus.active;

  UserModel copyWith({
    String? username,
    String? email,
    String? passwordHash,
    UserStatus? status,
    DateTime? activatedAt,
    DateTime? updatedAt,
  }) {
    return UserModel(
      id: id,
      username: username ?? this.username,
      email: email ?? this.email,
      passwordHash: passwordHash ?? this.passwordHash,
      status: status ?? this.status,
      createdAt: createdAt,
      activatedAt: activatedAt ?? this.activatedAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toPublicJson() {
    return {
      'id': id,
      'username': username,
      'email': email,
      'status': status.value,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'activatedAt': activatedAt?.toUtc().toIso8601String(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
    };
  }
}
