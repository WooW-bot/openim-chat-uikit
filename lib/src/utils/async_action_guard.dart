/// Lightweight guard that prevents duplicate invocations caused by concurrent
/// execution (in-flight lock) and/or rapid repeated taps (optional [cooldown]
/// throttle window using a monotonic [Stopwatch]).
class AsyncActionGuard {
  AsyncActionGuard({this.cooldown});

  /// Minimum interval between consecutive accepted invocations.
  /// When `null`, only concurrent in-flight calls are dropped.
  final Duration? cooldown;

  bool _running = false;
  final Stopwatch _stopwatch = Stopwatch();

  /// Whether an action executed through this guard is currently in flight.
  bool get isRunning => _running;

  /// Runs [action] if no run is currently active and [cooldown] has elapsed;
  /// otherwise returns `false` immediately without invoking [action].
  Future<bool> run(Future<void> Function() action) async {
    if (_running) return false;
    final cd = cooldown;
    if (cd != null && _stopwatch.isRunning && _stopwatch.elapsed < cd) {
      return false;
    }
    _running = true;
    _stopwatch
      ..reset()
      ..start();
    try {
      await action();
      return true;
    } finally {
      _running = false;
    }
  }
}
