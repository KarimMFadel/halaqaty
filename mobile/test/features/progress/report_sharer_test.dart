import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/progress/data/report_sharer.dart';

import '../../helpers/stub_auth_notifier.dart';

const _tenMinutes = Duration(minutes: 10);

void main() {
  testWidgets('a start deletes old pictures, then the rest ten minutes later',
      (tester) async {
    final calls = _record(tester);
    final container = _start(tester);
    await tester.pump();
    expect(calls, [('clear', _tenMinutes.inMilliseconds)]);

    await tester.pump(_tenMinutes);
    expect(calls, [
      ('clear', _tenMinutes.inMilliseconds),
      ('clear', _tenMinutes.inMilliseconds),
    ]);
    container.dispose();
  });

  testWidgets('a shared picture is deleted ten minutes later, not before',
      (tester) async {
    final calls = _record(tester);
    final container = _start(tester);
    final sharer = container.read(reportSharerProvider);
    await tester.pump(_tenMinutes);
    calls.clear();

    final picture = Uint8List.fromList([1, 2, 3]);
    expect(await sharer.share(picture), isTrue);
    expect(calls.single.$1, 'share');
    expect(calls.single.$2, picture);
    await tester.pump(_tenMinutes - const Duration(seconds: 1));
    expect(calls, hasLength(1));
    await tester.pump(const Duration(seconds: 1));
    expect(calls.last, ('clear', _tenMinutes.inMilliseconds));
    container.dispose();
  });

  testWidgets('coming back to the app deletes old pictures', (tester) async {
    final calls = _record(tester);
    final container = _start(tester);
    await tester.pump();
    calls.clear();

    // The phone may stop the timer while another app is in front.
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    expect(calls, isEmpty);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(calls, [('clear', _tenMinutes.inMilliseconds)]);
    container.dispose();
  });

  testWidgets('signing out deletes every picture at once', (tester) async {
    final calls = _record(tester);
    final container = _start(tester);
    await tester.pump();
    calls.clear();

    final auth =
        container.read(authControllerProvider.notifier) as StubAuthNotifier;
    auth.becomeUnauthenticated();
    await tester.pump();
    expect(calls, [('clear', 0)]);
    container.dispose();
  });

  testWidgets('a share list that does not open is reported', (tester) async {
    _record(tester, fails: true);
    final container = _start(tester);
    final sharer = container.read(reportSharerProvider);
    expect(await sharer.share(Uint8List(1)), isFalse);
    container.dispose();
  });

  testWidgets('a phone without the share list is reported', (tester) async {
    tester.binding.defaultBinaryMessenger
        .setMockMessageHandler('halaqaty/report_share', (_) async => null);
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMessageHandler('halaqaty/report_share', null));
    final container = _start(tester);
    final sharer = container.read(reportSharerProvider);
    expect(await sharer.share(Uint8List(1)), isFalse);
    container.dispose();
  });
}

ProviderContainer _start(WidgetTester tester) {
  final container = ProviderContainer(overrides: [
    authControllerProvider.overrideWith((_) => StubAuthNotifier(
        initialState: const AuthState(
            status: AuthStatus.authenticated, sessionId: 'auth-session'))),
  ]);
  container.read(reportSharerProvider);
  return container;
}

List<(String, Object?)> _record(WidgetTester tester, {bool fails = false}) {
  final calls = <(String, Object?)>[];
  const channel = MethodChannel('halaqaty/report_share');
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,
      (call) async {
    calls.add((call.method, call.arguments));
    if (fails) throw PlatformException(code: 'share_failed');
    return null;
  });
  addTearDown(() => tester.binding.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, null));
  return calls;
}
