import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/home/application/home_clock.dart';

const _hide = [AppLifecycleState.inactive, AppLifecycleState.hidden];
const _show = [AppLifecycleState.inactive, AppLifecycleState.resumed];

void main() {
  /// What the clock says after 10 minutes in front and an hour hidden, in
  /// which the two sources moved by [stopwatch] and [device].
  Future<Duration> elapsedAfter(WidgetTester tester,
      {required Duration stopwatch,
      required Duration device,
      List<AppLifecycleState> leave = _hide}) async {
    var ran = const Duration(minutes: 10);
    var time = DateTime.utc(2027, 1, 7, 16);
    final clock = HomeClock(stopwatch: () => ran, deviceTime: () => time);
    addTearDown(clock.dispose);
    leave.forEach(tester.binding.handleAppLifecycleStateChanged);
    ran += stopwatch;
    time = time.add(device);
    _show.forEach(tester.binding.handleAppLifecycleStateChanged);
    return clock.elapsed();
  }

  for (final (words, stopwatch, device, minutes) in [
    ('the sleep that the stopwatch missed', 5, 60, 70),
    ('nothing when the stopwatch ran on', 60, 60, 70),
    ('nothing when the device clock was put back', 60, -600, 70),
  ]) {
    testWidgets('on return it adds $words', (tester) async {
      expect(
          await elapsedAfter(tester,
              stopwatch: Duration(minutes: stopwatch),
              device: Duration(minutes: device)),
          Duration(minutes: minutes));
    });
  }

  testWidgets('a change of the device clock in front counts for nothing',
      (tester) async {
    expect(
        await elapsedAfter(tester,
            stopwatch: const Duration(minutes: 1),
            device: const Duration(hours: 5),
            leave: [AppLifecycleState.inactive]),
        const Duration(minutes: 11));
  });

  testWidgets('each sleep counts once', (tester) async {
    var time = DateTime.utc(2027, 1, 7, 16);
    final clock =
        HomeClock(stopwatch: () => Duration.zero, deviceTime: () => time);
    addTearDown(clock.dispose);
    for (var night = 0; night < 2; night++) {
      _hide.forEach(tester.binding.handleAppLifecycleStateChanged);
      time = time.add(const Duration(hours: 8));
      _show.forEach(tester.binding.handleAppLifecycleStateChanged);
    }
    expect(clock.elapsed(), const Duration(hours: 16));
  });
}
