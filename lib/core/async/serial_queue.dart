import 'dart:async';

/// Runs async operations one at a time, in the order they were added.
///
/// A failure reaches the caller that added the operation and never stops the
/// ones behind it.
class SerialQueue {
  Future<void> _tail = Future<void>.value();

  /// Completes once every operation added so far has finished.
  Future<void> get idle => _tail;

  Future<T> run<T>(Future<T> Function() operation) {
    final Future<T> result = _tail.then((_) => operation());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}
