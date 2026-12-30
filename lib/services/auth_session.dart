import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/app_user.dart';
import 'auth_api.dart';

/// Giữ phiên đăng nhập: lưu token, tự làm mới token và báo khi hết phiên.
class AuthSession extends ChangeNotifier {
  static const _storageKey = 'auth_session';
  static const _expired = 'Phiên đăng nhập đã hết hạn, vui lòng đăng nhập lại.';

  /// Nếu không chọn "Ghi nhớ", phiên vẫn sống qua F5 nhưng hết hạn khi đã
  /// đóng app quá khoảng thời gian này.
  static const _shortSession = Duration(minutes: 30);
  static const _refreshBefore = Duration(seconds: 60);

  final AuthApi api;
  final SharedPreferences _prefs;

  AuthTokens? _tokens;
  bool _remember = false;
  Timer? _refreshTimer;
  Timer? _aliveTimer;
  Future<void>? _refreshing;

  /// Lý do bị đưa về trang đăng nhập, hiển thị một lần.
  String? expiredMessage;

  AuthSession(this.api, this._prefs);

  bool get isLoggedIn => _tokens != null;
  AppUser? get user => _tokens?.user;

  Future<void> restore() async {
    final raw = _prefs.getString(_storageKey);
    if (raw == null) return;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      _remember = json['remember'] as bool;
      final lastSeen = DateTime.parse(json['lastSeen'] as String);
      if (!_remember && DateTime.now().difference(lastSeen) > _shortSession) {
        await _prefs.remove(_storageKey);
        expiredMessage = _expired;
        return;
      }
      _tokens = AuthTokens.fromJson(json['tokens'] as Map<String, dynamic>);
    } catch (_) {
      _tokens = null;
      await _prefs.remove(_storageKey);
      return;
    }

    if (_needsRefresh) {
      try {
        await _refresh();
      } on ApiException {
        // Mất mạng thì giữ phiên và thử lại sau; bị từ chối thì đã đăng xuất.
      }
    }
    if (isLoggedIn) _startTimers();
    notifyListeners();
  }

  Future<void> login(
    String username,
    String password, {
    required bool remember,
  }) async {
    final tokens = await api.login(username, password);
    _remember = remember;
    expiredMessage = null;
    _tokens = tokens;
    await _save();
    _startTimers();
    notifyListeners();
  }

  Future<void> logout() async {
    final refreshToken = _tokens?.refreshToken;
    await _clear();
    if (refreshToken != null) {
      try {
        await api.logout(refreshToken);
      } on ApiException {
        // Phiên trên máy này đã xóa, không cần chặn người dùng.
      }
    }
  }

  /// Lưu hồ sơ lên máy chủ rồi cập nhật người dùng trong phiên.
  Future<void> updateProfile(ProfileUpdate data) async {
    final user = await api.updateProfile(await validAccessToken(), data);
    // Nếu token đang được làm mới thì chờ xong, kẻo mất token vừa nhận.
    try {
      await _refreshing;
    } on ApiException {
      // _doRefresh đã xử lý.
    }
    final tokens = _tokens;
    if (tokens == null || tokens.user.username != user.username) return;
    _tokens = tokens.withUser(user);
    await _save();
    notifyListeners();
  }

  bool get _needsRefresh =>
      _tokens != null &&
      _tokens!.expiresAt.difference(DateTime.now()) <= _refreshBefore;

  /// Token còn hạn để gọi API hoặc Hub, tự làm mới nếu sắp hết hạn.
  Future<String> validAccessToken() async {
    if (_needsRefresh) await _refresh();
    final tokens = _tokens;
    if (tokens == null) {
      throw const ApiException(401, 'Phiên đăng nhập đã hết hạn.');
    }
    return tokens.accessToken;
  }

  /// Nhiều nơi cùng cần làm mới thì chỉ gọi máy chủ một lần.
  Future<void> _refresh() =>
      _refreshing ??= _doRefresh().whenComplete(() => _refreshing = null);

  Future<void> _doRefresh() async {
    final old = _tokens;
    if (old == null) return;
    try {
      final tokens = await api.refresh(old.refreshToken);
      if (!identical(_tokens, old)) return;
      _tokens = tokens;
      await _save();
      _scheduleRefresh();
    } on ApiException catch (e) {
      if (!identical(_tokens, old)) return;
      if (e.isNetworkError) {
        _scheduleRefresh(retry: true);
      } else {
        expiredMessage = _expired;
        await _clear();
      }
      rethrow;
    }
  }

  void _startTimers() {
    _scheduleRefresh();
    _aliveTimer?.cancel();
    _aliveTimer = Timer.periodic(const Duration(minutes: 1), (_) => _save());
  }

  void _scheduleRefresh({bool retry = false}) {
    _refreshTimer?.cancel();
    final tokens = _tokens;
    if (tokens == null) return;
    var delay = tokens.expiresAt.difference(DateTime.now()) - _refreshBefore;
    if (retry || delay < const Duration(seconds: 5)) {
      delay = const Duration(seconds: 5);
    }
    _refreshTimer = Timer(delay, () async {
      try {
        await _refresh();
      } on ApiException {
        // _doRefresh đã xử lý.
      }
    });
  }

  Future<void> _save() async {
    final tokens = _tokens;
    if (tokens == null) return;
    await _prefs.setString(
      _storageKey,
      jsonEncode({
        'remember': _remember,
        'lastSeen': DateTime.now().toIso8601String(),
        'tokens': tokens.toJson(),
      }),
    );
  }

  Future<void> _clear() async {
    _refreshTimer?.cancel();
    _aliveTimer?.cancel();
    _tokens = null;
    await _prefs.remove(_storageKey);
    notifyListeners();
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _aliveTimer?.cancel();
    super.dispose();
  }
}
