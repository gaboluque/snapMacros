import 'dart:async';

/// Runs async operations one at a time, in call order. The prefs-backed
/// stores read, change and rewrite a whole JSON blob, so two overlapping
/// operations would lose one of the updates.
class AsyncLock {
  Future<void> _tail = Future<void>.value();

  Future<T> synchronized<T>(Future<T> Function() op) {
    final done = Completer<void>();
    final previous = _tail;
    _tail = done.future;
    return previous.then((_) => op()).whenComplete(done.complete);
  }
}
