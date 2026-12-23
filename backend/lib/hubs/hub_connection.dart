import 'dart:convert';

import 'package:web_socket_channel/web_socket_channel.dart';

import '../services/jwt_service.dart';

class HubConnection {
  final String id;
  final AuthenticatedUser user;
  final WebSocketChannel channel;
  final Set<String> subscribedRoomIds = {};
  bool _closed = false;

  HubConnection({
    required this.id,
    required this.user,
    required this.channel,
  });

  bool get isClosed => _closed;

  void sendEvent(String event, Map<String, dynamic> data) {
    if (_closed) {
      return;
    }
    try {
      channel.sink.add(
        jsonEncode({
          'event': event,
          'data': data,
        }),
      );
    } catch (_) {
      _closed = true;
    }
  }

  Future<void> close() async {
    if (_closed) {
      return;
    }
    _closed = true;
    await channel.sink.close();
  }
}
