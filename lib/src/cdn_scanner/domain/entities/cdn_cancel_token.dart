import 'dart:async';

/// Cooperative cancellation token threaded through the CDN scanner pipeline
/// (repo -> engine -> Stage 1/2/3 probers) so cancelling a connection or
/// closing the scanner UI immediately aborts in-flight sockets and probes.
class CdnCancelToken {
  bool _cancelled = false;
  final Set<void Function()> _listeners = <void Function()>{};
  final Completer<void> _completer = Completer<void>();

  bool get isCancelled => _cancelled;

  Future<void> get onCancel => _completer.future;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    if (!_completer.isCompleted) {
      _completer.complete();
    }
    final snapshot = List<void Function()>.of(_listeners);
    _listeners.clear();
    for (final listener in snapshot) {
      try {
        listener();
      } catch (_) {
        // Never allow a single cleanup failure to block other listeners.
      }
    }
  }

  void addListener(void Function() listener) {
    if (_cancelled) {
      try {
        listener();
      } catch (_) {}
      return;
    }
    _listeners.add(listener);
  }

  void removeListener(void Function() listener) {
    _listeners.remove(listener);
  }
}
