import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/app_user.dart';

class RegisterData {
  final String fullName;
  final String email;
  final String username;
  final String password;
  final String? avatar;

  const RegisterData({
    required this.fullName,
    required this.email,
    required this.username,
    required this.password,
    this.avatar,
  });

  Map<String, dynamic> toJson() => {
    'fullName': fullName,
    'email': email,
    'username': username,
    'password': password,
    'avatar': avatar,
  };
}

/// Phần hồ sơ người dùng tự sửa được. Trường null nghĩa là để trống.
class ProfileUpdate {
  final String phone;
  final DateTime? birthDate;
  final String? gender;
  final String? avatar;

  const ProfileUpdate({
    required this.phone,
    this.birthDate,
    this.gender,
    this.avatar,
  });

  Map<String, dynamic> toJson() => {
    'phone': phone,
    'birthDate': dateToJson(birthDate),
    'gender': gender,
    'avatar': avatar,
  };
}

class AuthTokens {
  final String accessToken;
  final String refreshToken;
  final DateTime expiresAt;
  final AppUser user;

  const AuthTokens({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
    required this.user,
  });

  factory AuthTokens.fromJson(Map<String, dynamic> json) => AuthTokens(
    accessToken: json['accessToken'] as String,
    refreshToken: json['refreshToken'] as String,
    expiresAt: DateTime.parse(json['expiresAt'] as String),
    user: AppUser.fromJson(Map<String, dynamic>.from(json['user'] as Map)),
  );

  AuthTokens withUser(AppUser user) => AuthTokens(
    accessToken: accessToken,
    refreshToken: refreshToken,
    expiresAt: expiresAt,
    user: user,
  );

  Map<String, dynamic> toJson() => {
    'accessToken': accessToken,
    'refreshToken': refreshToken,
    'expiresAt': expiresAt.toUtc().toIso8601String(),
    'user': user.toJson(),
  };
}

class ApiException implements Exception {
  /// Mã HTTP, 0 nếu không tới được máy chủ.
  final int status;
  final String message;

  /// Lỗi theo từng trường, ví dụ {'username': 'Tên tài khoản đã tồn tại'}.
  final Map<String, String> fields;

  const ApiException(this.status, this.message, [this.fields = const {}]);

  bool get isNetworkError => status == 0 || status >= 500;

  @override
  String toString() => message;
}

abstract interface class AuthApi {
  Future<void> register(RegisterData data);
  Future<void> verifyOtp(String email, String code);
  Future<void> resendOtp(String email);
  Future<AuthTokens> login(String username, String password);
  Future<AuthTokens> refresh(String refreshToken);
  Future<void> logout(String refreshToken);

  /// Lưu hồ sơ của người đang đăng nhập, trả về hồ sơ sau khi lưu.
  Future<AppUser> updateProfile(String accessToken, ProfileUpdate data);
}

/// Gọi REST API đăng ký, đăng nhập, hồ sơ. Đường dẫn là tên tạm, sửa trong lớp này
/// khi nhóm Backend chốt.
class HttpAuthApi implements AuthApi {
  final String baseUrl;
  final http.Client _client;

  HttpAuthApi(this.baseUrl, [http.Client? client])
    : _client = client ?? http.Client();

  @override
  Future<void> register(RegisterData data) =>
      _post('/api/auth/register', data.toJson());

  @override
  Future<void> verifyOtp(String email, String code) =>
      _post('/api/auth/verify-otp', {'email': email, 'code': code});

  @override
  Future<void> resendOtp(String email) =>
      _post('/api/auth/resend-otp', {'email': email});

  @override
  Future<AuthTokens> login(String username, String password) async =>
      AuthTokens.fromJson(
        await _post('/api/auth/login', {
          'username': username,
          'password': password,
        }),
      );

  @override
  Future<AuthTokens> refresh(String refreshToken) async => AuthTokens.fromJson(
    await _post('/api/auth/refresh', {'refreshToken': refreshToken}),
  );

  @override
  Future<void> logout(String refreshToken) =>
      _post('/api/auth/logout', {'refreshToken': refreshToken});

  @override
  Future<AppUser> updateProfile(String accessToken, ProfileUpdate data) async =>
      AppUser.fromJson(
        await _send(
          'PUT',
          '/api/users/me',
          data.toJson(),
          accessToken: accessToken,
        ),
      );

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body) =>
      _send('POST', path, body);

  Future<Map<String, dynamic>> _send(
    String method,
    String path,
    Map<String, dynamic> body, {
    String? accessToken,
  }) async {
    final request = http.Request(method, Uri.parse('$baseUrl$path'))
      ..headers['Content-Type'] = 'application/json'
      ..body = jsonEncode(body);
    if (accessToken != null) {
      request.headers['Authorization'] = 'Bearer $accessToken';
    }

    final http.Response response;
    try {
      response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 15));
    } catch (_) {
      throw const ApiException(
        0,
        'Không kết nối được máy chủ. Vui lòng kiểm tra mạng.',
      );
    }

    Map<String, dynamic> json = const {};
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map<String, dynamic>) json = decoded;
    } on FormatException {
      // Phản hồi rỗng hoặc không phải JSON.
    }

    if (response.statusCode >= 200 && response.statusCode < 300) return json;

    final fields = json['fields'];
    throw ApiException(
      response.statusCode,
      json['message'] as String? ?? 'Có lỗi xảy ra, vui lòng thử lại.',
      fields is Map
          ? {for (final e in fields.entries) '${e.key}': '${e.value}'}
          : const {},
    );
  }
}
