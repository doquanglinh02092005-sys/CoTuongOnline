import 'dart:async';

/// Runs asynchronous operations that share a key one after another.
class KeyedLock {
  final Map<String, Future<void>> _tails = {};

  Future<T> synchronized<T>(String key, Future<T> Function() action) async {
    final previous = _tails[key] ?? Future<void>.value();
    final completer = Completer<void>();
    final next = previous.then((_) => completer.future);
    _tails[key] = next;

    await previous;
    try {
      return await action();
    } finally {
      completer.complete();
      if (identical(_tails[key], next)) {
        _tails.remove(key);
      }
    }
  }
}
