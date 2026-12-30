import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:signalr_netcore/signalr_client.dart';

import 'hub_contract.dart';
import 'realtime_hub.dart';

/// Hub client dùng SignalR (ASP.NET Core).
class SignalRHub implements RealtimeHub {
  final String url;
  final Future<String> Function() accessToken;

  final _status = ValueNotifier(HubStatus.disconnected);
  final _events = StreamController<HubEvent>.broadcast();

  HubConnection? _connection;
  Timer? _retryTimer;
  bool _wanted = false;

  SignalRHub({required this.url, required this.accessToken});

  @override
  ValueListenable<HubStatus> get status => _status;

  @override
  Stream<HubEvent> get events => _events.stream;

  @override
  Future<void> connect() async {
    if (_wanted) return;
    _wanted = true;
    _status.value = HubStatus.connecting;
    await _open();
  }

  Future<void> _open() async {
    final connection = HubConnectionBuilder()
        .withUrl(
          url,
          options: HttpConnectionOptions(accessTokenFactory: accessToken),
        )
        .withAutomaticReconnect(
          retryDelays: const [0, 1000, 2000, 5000, 5000, 10000, 10000],
        )
        .build();

    for (final name in HubEventName.all) {
      connection.on(name, (args) {
        final data = args != null && args.isNotEmpty ? args.first : null;
        _events.add(
          HubEvent(
            name,
            data is Map ? Map<String, dynamic>.from(data) : const {},
          ),
        );
      });
    }

    connection.onreconnecting(({error}) {
      if (identical(connection, _connection)) {
        _status.value = HubStatus.reconnecting;
      }
    });
    connection.onreconnected(({connectionId}) {
      if (identical(connection, _connection)) {
        _status.value = HubStatus.connected;
      }
    });
    connection.onclose(({error}) {
      if (identical(connection, _connection)) _retryLater();
    });

    _connection = connection;
    try {
      await connection.start();
      if (!identical(connection, _connection)) {
        await connection.stop();
        return;
      }
      _status.value = HubStatus.connected;
    } catch (_) {
      if (identical(connection, _connection)) _retryLater();
    }
  }

  /// Thư viện ngừng thử sau vài lần, nên tự mở kết nối mới cho đến khi được.
  void _retryLater() {
    _connection = null;
    if (!_wanted) {
      _status.value = HubStatus.disconnected;
      return;
    }
    _status.value = HubStatus.failed;
    _retryTimer?.cancel();
    _retryTimer = Timer(const Duration(seconds: 3), () {
      if (_wanted) _open();
    });
  }

  @override
  Future<void> retry() async {
    // Đang có lần thử khác chạy thì để lần đó làm tiếp.
    if (!_wanted || _connection != null) return;
    _retryTimer?.cancel();
    _status.value = HubStatus.reconnecting;
    await _open();
  }

  @override
  Future<void> disconnect() async {
    _wanted = false;
    _retryTimer?.cancel();
    final connection = _connection;
    _connection = null;
    _status.value = HubStatus.disconnected;
    await connection?.stop();
  }

  @override
  Future<Object?> invoke(String method, [List<Object?> args = const []]) async {
    final connection = _connection;
    if (connection == null || _status.value != HubStatus.connected) {
      throw const HubException('Mất kết nối máy chủ, vui lòng thử lại.');
    }
    try {
      return await connection.invoke(method, args: args.cast<Object>());
    } catch (e) {
      throw HubException(_readableError(e));
    }
  }

  /// SignalR gửi lỗi dạng "... HubException: Nội dung".
  static String _readableError(Object error) {
    final text = error.toString();
    const marker = 'HubException: ';
    final i = text.lastIndexOf(marker);
    return i < 0
        ? 'Không thực hiện được, vui lòng thử lại.'
        : text.substring(i + marker.length);
  }
}
