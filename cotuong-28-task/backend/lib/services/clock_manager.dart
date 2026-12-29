import 'dart:async';

import '../cache/room_board_cache.dart';
import '../cache/room_game_state.dart';
import '../models/chess_models.dart';

class ClockMoveComputation {
  final int elapsedMoveMs;
  final int redRemainingMs;
  final int blackRemainingMs;
  final bool timedOut;

  const ClockMoveComputation({
    required this.elapsedMoveMs,
    required this.redRemainingMs,
    required this.blackRemainingMs,
    required this.timedOut,
  });
}

typedef ClockSyncCallback = void Function(
  String roomId,
  Map<String, dynamic> payload,
);

typedef ClockTimeoutCallback = Future<void> Function(
  String roomId,
  ChessSide timedOutSide,
  ChessSide winnerSide,
);

typedef ReconnectGraceExpiredCallback = Future<void> Function(
  String roomId,
  String userId,
  ChessSide forfeitedSide,
  ChessSide winnerSide,
);

class ClockManager {
  final RoomBoardCache roomBoardCache;
  final Duration syncInterval;
  final Duration reconnectGracePeriod;
  final DateTime Function() _clock;

  ClockSyncCallback? onClockSync;
  ClockTimeoutCallback? onTimeout;
  ReconnectGraceExpiredCallback? onReconnectGraceExpired;

  final Map<String, Timer> _syncTimers = {};
  final Map<String, Timer> _timeoutTimers = {};
  final Map<String, Timer> _graceTimers = {};

  ClockManager({
    required this.roomBoardCache,
    this.syncInterval = const Duration(seconds: 1),
    this.reconnectGracePeriod = const Duration(seconds: 60),
    this.onClockSync,
    this.onTimeout,
    this.onReconnectGraceExpired,
    DateTime Function()? clock,
  }) : _clock = clock ?? (() => DateTime.now().toUtc());

  ClockMoveComputation computeAfterMove(RoomGameState state, DateTime now) {
    final nowUtc = now.toUtc();
    final elapsedRaw = state.lastTurnStartedAt == null
        ? 0
        : nowUtc.difference(state.lastTurnStartedAt!).inMilliseconds;
    final elapsedMoveMs = elapsedRaw < 0 ? 0 : elapsedRaw;

    var redRemainingMs = state.redRemainingMs;
    var blackRemainingMs = state.blackRemainingMs;

    if (state.untimed) {
      return ClockMoveComputation(
        elapsedMoveMs: elapsedMoveMs,
        redRemainingMs: redRemainingMs,
        blackRemainingMs: blackRemainingMs,
        timedOut: false,
      );
    }

    if (state.activeTurn == ChessSide.red) {
      final afterDeduct = redRemainingMs - elapsedMoveMs;
      if (afterDeduct <= 0) {
        return ClockMoveComputation(
          elapsedMoveMs: elapsedMoveMs,
          redRemainingMs: 0,
          blackRemainingMs: blackRemainingMs,
          timedOut: true,
        );
      }
      redRemainingMs = afterDeduct + state.incrementMs;
    } else {
      final afterDeduct = blackRemainingMs - elapsedMoveMs;
      if (afterDeduct <= 0) {
        return ClockMoveComputation(
          elapsedMoveMs: elapsedMoveMs,
          redRemainingMs: redRemainingMs,
          blackRemainingMs: 0,
          timedOut: true,
        );
      }
      blackRemainingMs = afterDeduct + state.incrementMs;
    }

    return ClockMoveComputation(
      elapsedMoveMs: elapsedMoveMs,
      redRemainingMs: redRemainingMs,
      blackRemainingMs: blackRemainingMs,
      timedOut: false,
    );
  }

  void startRoomClock(String roomId) {
    stopRoomClock(roomId);
    _syncTimers[roomId] = Timer.periodic(syncInterval, (_) {
      unawaited(checkAndSyncRoom(roomId));
    });
    rescheduleExactTimeout(roomId);
  }

  void rescheduleExactTimeout(String roomId) {
    _timeoutTimers.remove(roomId)?.cancel();
    final state = roomBoardCache.get(roomId);
    if (state == null || state.status != 'playing' || state.untimed) {
      return;
    }
    final remainingMs = state.currentRemainingMs(state.activeTurn, _clock());
    if (remainingMs <= 0) {
      unawaited(_triggerTimeout(roomId, state.activeTurn));
      return;
    }
    _timeoutTimers[roomId] = Timer(Duration(milliseconds: remainingMs), () {
      unawaited(checkAndSyncRoom(roomId));
    });
  }

  Future<void> checkAndSyncRoom(String roomId) async {
    final state = roomBoardCache.get(roomId);
    if (state == null || state.status != 'playing') {
      stopRoomClock(roomId);
      return;
    }
    if (state.untimed) {
      return;
    }

    final now = _clock();
    final redMs = state.currentRemainingMs(ChessSide.red, now);
    final blackMs = state.currentRemainingMs(ChessSide.black, now);

    if (state.activeTurn == ChessSide.red && redMs <= 0) {
      await _triggerTimeout(roomId, ChessSide.red);
      return;
    }
    if (state.activeTurn == ChessSide.black && blackMs <= 0) {
      await _triggerTimeout(roomId, ChessSide.black);
      return;
    }

    onClockSync?.call(roomId, {
      'roomId': roomId,
      'activeTurn': state.activeTurn.value,
      'redRemainingMs': redMs,
      'blackRemainingMs': blackMs,
      'serverTime': now.toIso8601String(),
    });
  }

  void stopRoomClock(String roomId) {
    _syncTimers.remove(roomId)?.cancel();
    _timeoutTimers.remove(roomId)?.cancel();
  }

  void startReconnectGraceTimer({
    required String roomId,
    required String userId,
    required ChessSide side,
    Duration? gracePeriodOverride,
  }) {
    final key = _graceKey(roomId, userId);
    _graceTimers.remove(key)?.cancel();
    final duration = gracePeriodOverride ?? reconnectGracePeriod;
    _graceTimers[key] = Timer(duration, () {
      _graceTimers.remove(key);
      final callback = onReconnectGraceExpired;
      if (callback != null) {
        unawaited(callback(roomId, userId, side, side.opposite));
      }
    });
  }

  bool cancelReconnectGraceTimer(String roomId, String userId) {
    final timer = _graceTimers.remove(_graceKey(roomId, userId));
    if (timer == null) {
      return false;
    }
    timer.cancel();
    return true;
  }

  bool hasActiveGraceTimer(String roomId, String userId) {
    return _graceTimers.containsKey(_graceKey(roomId, userId));
  }

  void cancelAllGraceTimersForRoom(String roomId) {
    final prefix = '$roomId:';
    final keys = _graceTimers.keys.where((key) => key.startsWith(prefix)).toList();
    for (final key in keys) {
      _graceTimers.remove(key)?.cancel();
    }
  }

  void dispose() {
    for (final timer in _syncTimers.values) {
      timer.cancel();
    }
    _syncTimers.clear();

    for (final timer in _timeoutTimers.values) {
      timer.cancel();
    }
    _timeoutTimers.clear();

    for (final timer in _graceTimers.values) {
      timer.cancel();
    }
    _graceTimers.clear();
  }

  Future<void> _triggerTimeout(String roomId, ChessSide timedOutSide) async {
    stopRoomClock(roomId);
    final callback = onTimeout;
    if (callback != null) {
      await callback(roomId, timedOutSide, timedOutSide.opposite);
    }
  }

  String _graceKey(String roomId, String userId) => '$roomId:$userId';
}
