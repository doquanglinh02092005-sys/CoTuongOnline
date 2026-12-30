import 'package:flutter/foundation.dart';

enum HubStatus {
  disconnected,
  connecting,
  connected,
  reconnecting,

  /// Thử nhiều lần không được; vẫn tự thử tiếp, người dùng có thể bấm Thử lại.
  failed,
}

class HubEvent {
  final String name;
  final Map<String, dynamic> data;

  const HubEvent(this.name, this.data);
}

class HubException implements Exception {
  final String message;

  const HubException(this.message);

  @override
  String toString() => message;
}

/// Kết nối thời gian thực, tách khỏi thư viện để có thể thay bằng bản demo.
abstract interface class RealtimeHub {
  ValueListenable<HubStatus> get status;
  Stream<HubEvent> get events;

  Future<void> connect();
  Future<void> disconnect();

  /// Thử nối lại ngay, không chờ lần tự thử tiếp theo.
  Future<void> retry();

  /// Gọi hàm trên Hub. Ném [HubException] nếu máy chủ từ chối.
  Future<Object?> invoke(String method, [List<Object?> args = const []]);
}
