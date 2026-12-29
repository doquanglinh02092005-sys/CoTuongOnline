import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../hubs/realtime_hub.dart';
import '../middlewares/auth_middleware.dart';
import '../middlewares/json_response.dart';
import '../models/api_error.dart';
import '../models/room_model.dart';
import '../services/call_service.dart';
import '../services/chat_service.dart';
import '../services/match_action_service.dart';
import '../services/room_service.dart';

/// Rooms, and everything that happens inside one. Routes live under /api/rooms.
class RoomController {
  final RoomService roomService;
  final RealtimeHub hub;
  final MatchActionService matchActions;
  final ChatService chat;
  final CallService calls;

  const RoomController({
    required this.roomService,
    required this.hub,
    required this.matchActions,
    required this.chat,
    required this.calls,
  });

  void addRoutes(Router router) {
    router.post('/', _create);
    router.get('/', _list);
    router.post('/join', _joinByCode);
    router.get('/<roomId>', _snapshot);
    router.post('/<roomId>/leave', _leave);

    router.get('/<roomId>/messages', _history);
    router.delete('/<roomId>/messages/<messageId>', _recall);

    router.post('/<roomId>/resign', _resign);
    router.post('/<roomId>/draw-offer', _offerDraw);
    router.post('/<roomId>/draw-offer/respond', _respondDraw);
    router.post('/<roomId>/save', _requestSave);
    router.post('/<roomId>/save/respond', _respondSave);
    router.post('/<roomId>/load', _requestLoad);
    router.post('/<roomId>/load/respond', _respondLoad);

    router.post('/<roomId>/call/<action>', _call);
  }

  String _userId(Request request) => requireAuthenticatedUser(request).userId;

  Future<Response> _create(Request request) async {
    final userId = _userId(request);
    final body = await readJsonBody(request);
    final snapshot = await roomService.createRoom(
      userId,
      CreateRoomRequest.fromJson(body),
    );
    return jsonCreated(snapshot.toJson());
  }

  Future<Response> _list(Request request) async {
    _userId(request);
    final query = request.url.queryParameters;
    final status = query['status'];
    final time = query['timeMinutes'];
    RoomStatus? wanted;
    if (status != null && status.isNotEmpty) {
      for (final value in RoomStatus.values) {
        if (value.value == status) {
          wanted = value;
        }
      }
      if (wanted == null) {
        throw CreateRoomRequest.invalid({'status': 'Trạng thái không hợp lệ.'});
      }
    }
    return jsonOk({
      'rooms': await roomService.listRooms(
        search: query['search'],
        status: wanted,
        timeMinutes: time == null ? null : int.tryParse(time),
      ),
    });
  }

  Future<Response> _joinByCode(Request request) async {
    final userId = _userId(request);
    final body = await readJsonBody(request);
    final password = body['password'];
    final snapshot = await roomService.joinByCode(
      userId: userId,
      code: (body['code'] ?? '').toString(),
      password: password is String ? password : null,
    );
    hub.subscribeUsers(snapshot.room.id, [userId]);
    hub.publishRoom(snapshot);
    return jsonOk(snapshot.toJson());
  }

  Future<Response> _snapshot(Request request, String roomId) async {
    final userId = _userId(request);
    final snapshot = await roomService.getRoomSnapshot(roomId);
    if (snapshot.room.passwordHash != null &&
        !snapshot.members.any((member) => member.userId == userId)) {
      throw const ApiException(
        statusCode: 403,
        code: 'NOT_IN_ROOM',
        message: 'Bạn không ở trong phòng này.',
      );
    }
    return jsonOk(snapshot.toJson());
  }

  Future<Response> _leave(Request request, String roomId) async {
    final snapshot = await hub.leaveRoom(
      roomId: roomId,
      userId: _userId(request),
    );
    return jsonOk({'room': snapshot.room.toJson()});
  }

  Future<Response> _history(Request request, String roomId) async {
    final before = request.url.queryParameters['before'];
    return jsonOk(
      await chat.history(
        userId: _userId(request),
        roomId: roomId,
        before: before == null ? null : int.tryParse(before),
      ),
    );
  }

  Future<Response> _recall(
    Request request,
    String roomId,
    String messageId,
  ) async {
    await chat.recall(userId: _userId(request), messageId: messageId);
    return jsonOk({'success': true});
  }

  Future<Response> _resign(Request request, String roomId) async {
    await matchActions.resign(userId: _userId(request), roomId: roomId);
    return jsonOk({'success': true});
  }

  Future<Response> _offerDraw(Request request, String roomId) async {
    final expiresAt = await matchActions.offerDraw(
      userId: _userId(request),
      roomId: roomId,
    );
    return jsonOk({'success': true, 'expiresAt': expiresAt.toIso8601String()});
  }

  Future<Response> _respondDraw(Request request, String roomId) async {
    final userId = _userId(request);
    final body = await readJsonBody(request);
    await matchActions.respondDraw(
      userId: userId,
      roomId: roomId,
      accept: body['accept'] == true,
    );
    return jsonOk({'success': true});
  }

  Future<Response> _requestSave(Request request, String roomId) async {
    await matchActions.requestSave(userId: _userId(request), roomId: roomId);
    return jsonOk({'success': true});
  }

  Future<Response> _respondSave(Request request, String roomId) async {
    final userId = _userId(request);
    final body = await readJsonBody(request);
    final saved = await matchActions.respondSave(
      userId: userId,
      roomId: roomId,
      accept: body['accept'] == true,
    );
    return jsonOk({'success': true, 'savedGame': saved?.toJson()});
  }

  Future<Response> _requestLoad(Request request, String roomId) async {
    final userId = _userId(request);
    final body = await readJsonBody(request);
    await matchActions.requestLoad(
      userId: userId,
      roomId: roomId,
      savedGameId: (body['savedGameId'] ?? '').toString(),
    );
    return jsonOk({'success': true});
  }

  Future<Response> _respondLoad(Request request, String roomId) async {
    final userId = _userId(request);
    final body = await readJsonBody(request);
    await matchActions.respondLoad(
      userId: userId,
      roomId: roomId,
      accept: body['accept'] == true,
    );
    return jsonOk({'success': true});
  }

  Future<Response> _call(Request request, String roomId, String action) async {
    final userId = _userId(request);
    switch (action) {
      case 'invite':
        final body = await readJsonBody(request);
        final call = await calls.invite(
          userId: userId,
          roomId: roomId,
          video: body['video'] != false,
        );
        return jsonCreated({'call': call.toJson()});
      case 'accept':
        calls.accept(userId: userId, roomId: roomId);
      case 'reject':
        calls.reject(userId: userId, roomId: roomId);
      case 'cancel':
        calls.cancel(userId: userId, roomId: roomId);
      case 'end':
        calls.end(userId: userId, roomId: roomId);
      default:
        throw const ApiException(
          statusCode: 404,
          code: 'NOT_FOUND',
          message: 'Unknown call action.',
        );
    }
    return jsonOk({'success': true});
  }
}
