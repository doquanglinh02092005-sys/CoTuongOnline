import 'dart:async';

import 'room_game_state.dart';

class RoomBoardCache {
  final Duration idleTtl;
  final Map<String, RoomGameState> _states = {};
  final Map<String, Future<void>> _roomLocks = {};
  final DateTime Function() _clock;

  RoomBoardCache({
    this.idleTtl = const Duration(minutes: 30),
    DateTime Function()? clock,
  }) : _clock = clock ?? (() => DateTime.now().toUtc());

  RoomGameState? get(String roomId) {
    final state = _states[roomId];
    if (state == null) {
      return null;
    }
    if (_isExpired(state)) {
      _states.remove(roomId);
      return null;
    }
    return state;
  }

  bool contains(String roomId) => get(roomId) != null;

  void set(String roomId, RoomGameState state) {
    _states[roomId] = state.copyWith(updatedAt: _clock());
  }

  RoomGameState? evict(String roomId) {
    return _states.remove(roomId);
  }

  int evictExpired() {
    final expiredIds = <String>[];
    for (final entry in _states.entries) {
      if (_isExpired(entry.value)) {
        expiredIds.add(entry.key);
      }
    }
    for (final id in expiredIds) {
      _states.remove(id);
    }
    return expiredIds.length;
  }

  List<String> get activeRoomIds {
    evictExpired();
    return List<String>.unmodifiable(_states.keys);
  }

  Future<T> runAtomic<T>(
    String roomId,
    FutureOr<T> Function(RoomGameState? current) operation,
  ) async {
    final previous = _roomLocks[roomId] ?? Future<void>.value();
    final completer = Completer<void>();
    final nextLock = previous.then((_) => completer.future);
    _roomLocks[roomId] = nextLock;

    await previous;
    try {
      return await operation(get(roomId));
    } finally {
      completer.complete();
      if (identical(_roomLocks[roomId], nextLock)) {
        _roomLocks.remove(roomId);
      }
    }
  }

  Future<RoomGameState> atomicUpdate(
    String roomId,
    FutureOr<RoomGameState> Function(RoomGameState? current) updater,
  ) {
    return runAtomic<RoomGameState>(roomId, (current) async {
      final updated = await updater(current);
      set(roomId, updated);
      return _states[roomId]!;
    });
  }

  Map<String, dynamic>? snapshot(String roomId) {
    final state = get(roomId);
    if (state == null) {
      return null;
    }
    return state.toSnapshotJson(now: _clock());
  }

  bool _isExpired(RoomGameState state) {
    if (state.status == 'playing') {
      return false;
    }
    return _clock().difference(state.updatedAt) >= idleTtl;
  }
}
