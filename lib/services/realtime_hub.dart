import 'package:flutter/foundation.dart';

enum HubStatus { disconnected, connecting, connected, reconnecting }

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

  /// Gọi hàm trên Hub. Ném [HubException] nếu máy chủ từ chối.
  Future<Object?> invoke(String method, [List<Object?> args = const []]);
}
