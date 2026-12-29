import 'dart:async';

import 'package:uuid/uuid.dart';

import '../hubs/realtime_hub.dart';
import '../models/api_error.dart';
import '../models/room_member_model.dart';
import '../repositories/interfaces.dart';

class CallSession {
  final String id;
  final String roomId;
  final String callerId;
  final String calleeId;
  final bool video;
  bool active = false;
  Timer? ringTimer;

  CallSession({
    required this.id,
    required this.roomId,
    required this.callerId,
    required this.calleeId,
    required this.video,
  });

  bool has(String userId) => userId == callerId || userId == calleeId;

  String other(String userId) => userId == callerId ? calleeId : callerId;

  Map<String, dynamic> toJson() => {
        'callId': id,
        'roomId': roomId,
        'callerId': callerId,
        'calleeId': calleeId,
        'video': video,
        'state': active ? 'active' : 'ringing',
      };
}

/// Voice and video call signalling between the two players (MC-135). The media
/// itself goes directly between the browsers.
class CallService {
  final RealtimeHub hub;
  final RoomRepository roomRepository;
  final RoomMemberRepository roomMemberRepository;
  final Duration ringTimeout;
  final Duration disconnectGrace;
  final Uuid _uuid;
  final DateTime Function() _clock;

  final Map<String, CallSession> _calls = {};
  final Map<String, Timer> _graceTimers = {};

  CallService({
    required this.hub,
    required this.roomRepository,
    required this.roomMemberRepository,
    this.ringTimeout = const Duration(seconds: 30),
    this.disconnectGrace = const Duration(seconds: 15),
    Uuid? uuid,
    DateTime Function()? clock,
  })  : _uuid = uuid ?? const Uuid(),
        _clock = clock ?? (() => DateTime.now().toUtc()) {
    hub.registerEvent('call:invite', (userId, data) async {
      await invite(
        userId: userId,
        roomId: _roomIdOf(data),
        video: data['video'] != false,
      );
    });
    hub.registerEvent('call:accept', (userId, data) async {
      accept(userId: userId, roomId: _roomIdOf(data));
    });
    hub.registerEvent('call:reject', (userId, data) async {
      reject(userId: userId, roomId: _roomIdOf(data));
    });
    hub.registerEvent('call:cancel', (userId, data) async {
      cancel(userId: userId, roomId: _roomIdOf(data));
    });
    hub.registerEvent('call:end', (userId, data) async {
      end(userId: userId, roomId: _roomIdOf(data));
    });
    hub.registerEvent('call:signal', (userId, data) async {
      signal(userId: userId, roomId: _roomIdOf(data), payload: data['signal']);
    });
    hub.memberLeftListeners.add((roomId) => unawaited(_checkMembers(roomId)));
    hub.userConnectedListeners.add((userId) {
      _graceTimers.remove(userId)?.cancel();
    });
    hub.userDisconnectedListeners.add(_onDisconnected);
  }

  CallSession? callIn(String roomId) => _calls[roomId];

  Future<CallSession> invite({
    required String userId,
    required String roomId,
    required bool video,
  }) async {
    final room = await roomRepository.findById(roomId);
    final members = room == null
        ? const <RoomMemberModel>[]
        : await roomMemberRepository.findByRoomId(roomId);
    final players = members.where((m) => m.role.isPlayer).toList();
    if (room == null || !players.any((m) => m.userId == userId)) {
      throw const ApiException(
        statusCode: 403,
        code: 'NOT_A_PLAYER',
        message: 'Chỉ người chơi trong phòng mới gọi được.',
      );
    }
    if (!room.allowVideoChat) {
      throw const ApiException(
        statusCode: 403,
        code: 'CALL_DISABLED',
        message: 'Phòng này đã tắt gọi video.',
      );
    }
    if (players.length < 2) {
      throw const ApiException(
        statusCode: 409,
        code: 'CALL_NEEDS_TWO_PLAYERS',
        message: 'Cần đủ hai người trong phòng mới gọi được.',
      );
    }
    final calleeId = players.firstWhere((m) => m.userId != userId).userId;
    if (!hub.isUserConnected(calleeId)) {
      throw const ApiException(
        statusCode: 409,
        code: 'CALLEE_OFFLINE',
        message: 'Đối thủ đang không trực tuyến.',
      );
    }
    if (_calls.containsKey(roomId)) {
      throw const ApiException(
        statusCode: 409,
        code: 'CALL_IN_PROGRESS',
        message: 'Phòng đang có một cuộc gọi.',
      );
    }

    final call = CallSession(
      id: _uuid.v4(),
      roomId: roomId,
      callerId: userId,
      calleeId: calleeId,
      video: video,
    );
    _calls[roomId] = call;
    call.ringTimer = Timer(ringTimeout, () {
      _finish(call, 'call:no_answer', {'message': 'Không trả lời'});
    });
    final expiresAt = _clock().add(ringTimeout).toIso8601String();
    hub.notifyUsers([calleeId], 'call:incoming', {
      ...call.toJson(),
      'expiresAt': expiresAt,
    });
    hub.notifyUsers([userId], 'call:ringing', {
      ...call.toJson(),
      'expiresAt': expiresAt,
    });
    return call;
  }

  void accept({required String userId, required String roomId}) {
    final call = _requireRinging(userId, roomId, asCaller: false);
    call.ringTimer?.cancel();
    call.active = true;
    hub.notifyUsers(
      [call.callerId, call.calleeId],
      'call:accepted',
      call.toJson(),
    );
  }

  void reject({required String userId, required String roomId}) {
    final call = _requireRinging(userId, roomId, asCaller: false);
    _finish(call, 'call:rejected', {'byUserId': userId});
  }

  void cancel({required String userId, required String roomId}) {
    final call = _requireRinging(userId, roomId, asCaller: true);
    _finish(call, 'call:cancelled', {'byUserId': userId});
  }

  void end({required String userId, required String roomId}) {
    final call = _requireParticipant(userId, roomId);
    _finish(call, 'call:ended', {'byUserId': userId, 'reason': 'hangup'});
  }

  /// Passes a WebRTC offer, answer or candidate to the other side.
  void signal({
    required String userId,
    required String roomId,
    required Object? payload,
  }) {
    final call = _requireParticipant(userId, roomId);
    hub.notifyUsers([call.other(userId)], 'call:signal', {
      'roomId': roomId,
      'callId': call.id,
      'fromUserId': userId,
      'signal': payload,
    });
  }

  void _finish(CallSession call, String event, Map<String, dynamic> extra) {
    if (!identical(_calls[call.roomId], call)) {
      return;
    }
    call.ringTimer?.cancel();
    _calls.remove(call.roomId);
    hub.notifyUsers([call.callerId, call.calleeId], event, {
      ...call.toJson(),
      ...extra,
    });
  }

  Future<void> _checkMembers(String roomId) async {
    final call = _calls[roomId];
    if (call == null) {
      return;
    }
    final members = await roomMemberRepository.findByRoomId(roomId);
    final ids = members.map((m) => m.userId).toSet();
    if (!ids.contains(call.callerId) || !ids.contains(call.calleeId)) {
      _finish(call, 'call:ended', {'reason': 'left_room'});
    }
  }

  void _onDisconnected(String userId) {
    if (!_calls.values.any((call) => call.has(userId))) {
      return;
    }
    _graceTimers.remove(userId)?.cancel();
    _graceTimers[userId] = Timer(disconnectGrace, () {
      _graceTimers.remove(userId);
      for (final call in _calls.values.where((c) => c.has(userId)).toList()) {
        _finish(call, 'call:ended', {'reason': 'disconnected'});
      }
    });
  }

  CallSession _requireParticipant(String userId, String roomId) {
    final call = _calls[roomId];
    if (call == null || !call.has(userId)) {
      throw const ApiException(
        statusCode: 409,
        code: 'NO_CALL',
        message: 'Không có cuộc gọi nào.',
      );
    }
    return call;
  }

  CallSession _requireRinging(
    String userId,
    String roomId, {
    required bool asCaller,
  }) {
    final call = _requireParticipant(userId, roomId);
    if (call.active || (call.callerId == userId) != asCaller) {
      throw const ApiException(
        statusCode: 409,
        code: 'INVALID_CALL_STATE',
        message: 'Thao tác không hợp với cuộc gọi hiện tại.',
      );
    }
    return call;
  }

  static String _roomIdOf(Map<String, dynamic> data) {
    final roomId = data['roomId'];
    if (roomId is! String || roomId.isEmpty) {
      throw const ApiException(
        statusCode: 400,
        code: 'VALIDATION_ERROR',
        message: 'roomId is required.',
      );
    }
    return roomId;
  }
}
