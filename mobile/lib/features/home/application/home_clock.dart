import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Time that only passes: a change of the device's clock while Home is open
/// does not move it.
///
/// A stopwatch stands still while the phone sleeps. For the time that the app
/// was hidden, the device's clock counts instead when it says more.
class HomeClock {
  HomeClock({
    Duration Function()? stopwatch,
    required DateTime Function() deviceTime,
  })  : _stopwatch = stopwatch ?? _startStopwatch(),
        _deviceTime = deviceTime {
    _lifecycle = AppLifecycleListener(onHide: _onHide, onShow: _onShow);
  }

  final Duration Function() _stopwatch;
  final DateTime Function() _deviceTime;
  late final AppLifecycleListener _lifecycle;
  Duration _slept = Duration.zero;
  ({Duration elapsed, DateTime deviceTime})? _hidden;

  static Duration Function() _startStopwatch() {
    final stopwatch = Stopwatch()..start();
    return () => stopwatch.elapsed;
  }

  Duration elapsed() => _stopwatch() + _slept;

  void _onHide() =>
      _hidden = (elapsed: _stopwatch(), deviceTime: _deviceTime());

  void _onShow() {
    final hidden = _hidden;
    if (hidden == null) return;
    _hidden = null;
    final missed = _deviceTime().difference(hidden.deviceTime) -
        (_stopwatch() - hidden.elapsed);
    if (missed > Duration.zero) _slept += missed;
  }

  void dispose() => _lifecycle.dispose();
}

/// The device's own clock. Tests inject it.
final homeDeviceTimeProvider =
    Provider<DateTime Function()>((_) => DateTime.now);

/// How long Home's clock has run. Tests inject it.
final homeStopwatchProvider = Provider<Duration Function()>((ref) {
  final clock = HomeClock(deviceTime: ref.watch(homeDeviceTimeProvider));
  ref.onDispose(clock.dispose);
  return clock.elapsed;
});
