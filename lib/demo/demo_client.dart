import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../game/bot_engine.dart';
import '../game/xiangqi_rules.dart';
import '../models/app_user.dart';
import '../models/chess_piece.dart';
import '../models/game_snapshot.dart';
import '../services/auth_api.dart';
import '../services/hub_contract.dart';
import '../services/realtime_hub.dart';
import 'demo_server.dart';

/// AuthApi nối thẳng vào [DemoServer] trong bộ nhớ.
class DemoAuthApi implements AuthApi {
  final DemoServer server;

  /// Nơi giữ hồ sơ đã sửa, vì [DemoServer] mất dữ liệu khi F5.
  final SharedPreferences? prefs;

  DemoAuthApi(this.server, [this.prefs]);

  static String _profileKey(String username) => 'demo_profile_$username';

  AuthTokens _withSavedProfile(AuthTokens tokens) {
    final raw = prefs?.getString(_profileKey(tokens.user.username));
    if (raw == null) return tokens;
    return tokens.withUser(
      AppUser.fromJson(jsonDecode(raw) as Map<String, dynamic>),
    );
  }

  Future<T> _run<T>(T Function() action) async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    return action();
  }

  @override
  Future<void> register(RegisterData data) => _run(() => server.register(data));

  @override
  Future<void> verifyOtp(String email, String code) =>
      _run(() => server.verifyOtp(email, code));

  @override
  Future<void> resendOtp(String email) => _run(() => server.sendOtp(email));

  @override
  Future<void> forgotPassword(String email) =>
      _run(() => server.sendOtp(email, reset: true));

  @override
  Future<void> resetPassword(String email, String code, String newPassword) =>
      _run(() => server.resetPassword(email, code, newPassword));

  @override
  Future<AuthTokens> login(String username, String password) =>
      _run(() => _withSavedProfile(server.login(username, password)));

  @override
  Future<AuthTokens> refresh(String refreshToken) =>
      _run(() => _withSavedProfile(server.refresh(refreshToken)));

  @override
  Future<void> logout(String refreshToken) async {}

  @override
  Future<AppUser> updateProfile(String accessToken, ProfileUpdate data) async {
    final user = await _run(() => server.updateProfile(accessToken, data));
    await prefs?.setString(
      _profileKey(user.username),
      jsonEncode(user.toJson()),
    );
    return user;
  }
}

/// Hub nối thẳng vào [DemoServer] trong bộ nhớ.
class DemoHub implements RealtimeHub {
  final DemoServer server;
  final Future<String> Function() accessToken;

  final _status = ValueNotifier(HubStatus.disconnected);
  final _events = StreamController<HubEvent>.broadcast();
  String? _username;

  DemoHub(this.server, this.accessToken);

  @override
  ValueListenable<HubStatus> get status => _status;

  @override
  Stream<HubEvent> get events => _events.stream;

  void _receive(String event, Map<String, dynamic> data) =>
      _events.add(HubEvent(event, data));

  @override
  Future<void> connect() async {
    final username = server.userOfToken(await accessToken());
    if (username == null) throw const HubException('Token không hợp lệ.');
    _username = username;
    server.connect(username, _receive);
    _status.value = HubStatus.connected;
  }

  @override
  Future<void> retry() => connect();

  @override
  Future<void> disconnect() async {
    final username = _username;
    _username = null;
    if (username != null) server.disconnect(username, _receive);
    _status.value = HubStatus.disconnected;
  }

  @override
  Future<Object?> invoke(String method, [List<Object?> args = const []]) async {
    final username = _username;
    if (username == null) throw const HubException('Mất kết nối máy chủ.');
    try {
      return server.invoke(username, method, args);
    } on DemoError catch (e) {
      throw HubException(e.message);
    }
  }
}

/// Đối thủ ảo của chế độ demo: nhận lời mời, sẵn sàng, đánh cờ và trả lời chat.
class DemoFriend {
  static const username = 'KyThu2026';

  final DemoServer server;
  final _bot = LocalBotEngine();
  final _random = Random();

  DemoFriend(this.server) {
    server.connect(username, _receive);
  }

  void _receive(String event, Map<String, dynamic> data) {
    switch (event) {
      case HubEventName.inviteReceived:
        _later(1500, HubMethod.respondInvite, [data['id'], true]);
        _later(3000, HubMethod.setReady, [true]);
      case HubEventName.gameStarted:
      case HubEventName.gameUpdated:
        _play(GameSnapshot.fromJson(data));
      case HubEventName.messageReceived:
        if (data['sender'] != username) {
          _later(1200, HubMethod.sendMessage, [
            const [
              'Chào bạn!',
              'Nước này hay đấy.',
              'Để mình suy nghĩ chút.',
            ][_random.nextInt(3)],
          ]);
        }
      case HubEventName.callSignal:
        if (data['type'] == 'ring') {
          _later(2500, HubMethod.sendCallSignal, ['reject', null]);
        }
    }
  }

  void _later(int ms, String method, List<Object?> args) {
    Timer(Duration(milliseconds: ms), () {
      try {
        server.invoke(username, method, args);
      } on DemoError {
        // Phòng hoặc ván đã đổi trạng thái, bỏ qua.
      }
    });
  }

  Future<void> _play(GameSnapshot game) async {
    if (game.result != null) {
      _later(2000, HubMethod.setReady, [true]);
      return;
    }
    if (game.drawOfferFrom != null && game.drawOfferFrom != username) {
      _later(1500, HubMethod.respondDraw, [game.gameId, _random.nextBool()]);
    }
    final red = game.red == username;
    if (red != game.redTurn) return;

    var pieces = ChessPiece.initialPieces();
    for (final m in game.moves) {
      pieces = XiangqiRules.applyToPieces(pieces, m);
    }
    final move = await _bot.chooseMove(
      XiangqiRules.toBoard(pieces),
      red,
      BotLevel.medium,
    );
    if (move != null) {
      _later(900, HubMethod.makeMove, [game.gameId, ...move.toJson()]);
    }
  }
}
