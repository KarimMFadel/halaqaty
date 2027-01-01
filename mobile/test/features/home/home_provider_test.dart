import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';
import 'package:halaqaty_mobile/features/home/application/home_clock.dart';
import 'package:halaqaty_mobile/features/home/application/home_provider.dart';
import 'package:halaqaty_mobile/features/home/domain/home_models.dart';
import 'package:halaqaty_mobile/features/notifications/application/notification_history_controller.dart';
import 'package:halaqaty_mobile/features/notifications/domain/notification_models.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';
import 'package:halaqaty_mobile/features/scheduling/application/calendar_controller.dart';

import '../../helpers/home_examples.dart';
import '../../helpers/home_server.dart';
import '../../helpers/stub_auth_notifier.dart';

/// The moment of the shared examples.
final _exampleTime = DateTime.utc(2027, 1, 7, 16);

void main() {
  for (final name in homeExamples.keys) {
    test('reads the shared answer $name', () {
      final home = Home.fromJson(homeExample(name));
      expect(home.generatedAt, _exampleTime);
      expect(
          home.learning != null || home.circles != null || home.start != null,
          isTrue);
    });
  }

  testWidgets(
      'loads when Home appears, and again each time it returns',
      (tester) => _run(tester, homeExample('student-normal'), (home) async {
            expect(home.server.reads, 1);
            expect(home.state.home?.learning, isNotNull);

            home.setVisible(false);
            await home.wait(const Duration(hours: 1));
            expect(home.server.reads, 1);

            home.server.answer = homeExample('staff-quiet');
            home.setVisible(true);
            await home.wait(const Duration(seconds: 1));
            expect(home.state.home?.circles, isNotNull);
          }));

  testWidgets(
      'a burst of notices loads once at once and once more after 10 seconds, '
      'with the last change',
      (tester) => _run(tester, homeExample('staff-normal'), (home) async {
            for (var i = 0; i < 5; i++) {
              home.notify();
              await home.wait(const Duration(milliseconds: 500));
            }
            expect(home.server.reads, 2);

            home.server.answer = homeExample('staff-quiet');
            home.notify();
            await home.wait(const Duration(seconds: 7));
            expect(home.server.reads, 2);
            await home.wait(const Duration(seconds: 1));
            expect(home.server.reads, 3);
            expect(home.state.home?.circles?.waiting.count, 0);

            await home.wait(const Duration(minutes: 1));
            expect(home.server.reads, 3);
          }));

  testWidgets(
      'a notice during a load asks again, because the answer may be older',
      (tester) => _run(tester, homeExample('staff-normal'), (home) async {
            final gate = home.server.gate = Completer<void>();
            unawaited(home.controller.load());
            await home.wait(const Duration(milliseconds: 10));
            home.server.answer = homeExample('staff-quiet');
            home.notify();
            gate.complete();
            await home.wait(const Duration(milliseconds: 10));
            expect(home.state.home?.circles?.waiting.count, 0);
          }));

  testWidgets(
      'a notice while Home is hidden waits for its return',
      (tester) => _run(tester, homeExample('staff-normal'), (home) async {
            home.setVisible(false);
            home.notify();
            await home.wait(const Duration(minutes: 1));
            expect(home.server.reads, 1);
            home.setVisible(true);
            await home.wait(const Duration(milliseconds: 10));
            expect(home.server.reads, 2);
          }));

  testWidgets(
      'an answer that comes after Home was left starts no new waiting',
      (tester) => _run(tester, homeExample('student-live'), (home) async {
            final gate = home.server.gate = Completer<void>();
            unawaited(home.controller.load());
            await home.wait(const Duration(milliseconds: 10));
            home.setVisible(false);
            gate.complete();
            await home.wait(const Duration(minutes: 10));
            expect(home.server.reads, 2);
          }));

  testWidgets(
      'a returned connection loads at once, also right after a notice',
      (tester) => _run(tester, homeExample('student-normal'), (home) async {
            home.notify();
            await home.wait(const Duration(milliseconds: 10));
            home.reconnect();
            await home.wait(const Duration(milliseconds: 10));
            expect(home.server.reads, 3);
          }));

  testWidgets(
      'a live session that ends without a notice is gone within a minute',
      (tester) => _run(tester, homeExample('student-live'), (home) async {
            home.server.answer = homeExample('student-normal');
            await home.wait(const Duration(seconds: 59));
            expect(home.state.home?.learning?.session?.state,
                HomeSessionState.live);
            await home.wait(const Duration(seconds: 1));
            expect(home.state.home?.learning?.session?.state,
                HomeSessionState.upcoming);
            final reads = home.server.reads;
            await home.wait(const Duration(minutes: 5));
            expect(home.server.reads, reads);
          }));

  for (final (state, edge) in [('upcoming', 'starts_at'), ('due', 'ends_at')]) {
    testWidgets('loads when the $state session reaches its $edge', (tester) {
      final answer = homeExample('student-normal');
      (answer['learning'] as Map)['session'] = {
        ...(answer['learning'] as Map)['session'] as Map<String, dynamic>,
        'state': state,
        'starts_at': '2027-01-07T15:30:00Z',
        edge: '2027-01-07T16:20:00Z',
      };
      return _run(tester, answer, (home) async {
        await home.wait(const Duration(minutes: 19, seconds: 59));
        expect(home.server.reads, 1);
        home.server.answer = homeExample('student-live');
        await home.wait(const Duration(seconds: 1));
        expect(home.server.reads, 2);
      });
    });
  }

  testWidgets(
      'a session whose start could not be loaded is asked for each minute',
      (tester) {
    final answer = homeExample('student-normal');
    ((answer['learning'] as Map)['session'] as Map)['starts_at'] =
        '2027-01-07T16:05:00Z';
    return _run(tester, answer, (home) async {
      home.server.answer = null;
      await home.wait(const Duration(minutes: 5));
      expect(home.server.reads, 2);
      expect(home.state.hasFailed, isTrue);
      home.server.answer = homeExample('student-live');
      await home.wait(const Duration(minutes: 1));
      expect(home.state.home?.learning?.session?.state, HomeSessionState.live);
    });
  });

  testWidgets('a session of an unknown kind is not asked for again and again',
      (tester) {
    final answer = homeExample('student-normal');
    ((answer['learning'] as Map)['session'] as Map)
      ..['state'] = 'postponed'
      ..['starts_at'] = '2027-01-07T15:00:00Z';
    return _run(tester, answer, (home) async {
      expect(
          home.state.home?.learning?.session?.state, HomeSessionState.unknown);
      await home.wait(const Duration(hours: 1));
      expect(home.server.reads, 1);
    });
  });

  for (final side in ['learning', 'circles']) {
    testWidgets('the session of the $side side loads Home at its start',
        (tester) {
      final answer = homeExample('both-normal');
      for (final name in ['learning', 'circles']) {
        ((answer[name] as Map)['session'] as Map)['starts_at'] =
            name == side ? '2027-01-07T16:20:00Z' : '2027-01-09T16:00:00Z';
      }
      return _run(tester, answer, (home) async {
        await home.wait(const Duration(minutes: 19));
        expect(home.server.reads, 1);
        await home.wait(const Duration(minutes: 1));
        expect(home.server.reads, 2);
      });
    });
  }

  // Cairo is two hours ahead of UTC in winter and three in summer. Its clocks
  // change at midnight: in April that hour is missing, in October it repeats.
  for (final (zone, now, midnight) in [
    ('Africa/Cairo', '2027-01-07T16:00:00Z', '2027-01-07T22:00:00Z'),
    ('Asia/Tokyo', '2027-01-07T16:00:00Z', '2027-01-08T15:00:00Z'),
    ('Africa/Cairo', '2027-04-29T19:00:00Z', '2027-04-29T22:00:00Z'),
    ('Africa/Cairo', '2027-10-28T19:00:00Z', '2027-10-28T22:00:00Z'),
  ]) {
    testWidgets('loads when $now becomes the next day in $zone', (tester) {
      final start = DateTime.parse(now);
      return _run(tester, _quietAt(start), (home) async {
        final wait = DateTime.parse(midnight).difference(start);
        await home.wait(wait - const Duration(seconds: 1));
        expect(home.server.reads, 1);

        home.server.answer = _quietAt(DateTime.parse(midnight));
        await home.wait(const Duration(seconds: 1));
        expect(home.server.reads, 2);
        await home.wait(const Duration(hours: 20));
        expect(home.server.reads, 2);
      }, timezone: zone);
    });
  }

  testWidgets(
      'a new day that could not be loaded is asked for each minute',
      (tester) => _run(tester, homeExample('staff-quiet'), (home) async {
            home.server.answer = null;
            await home.wait(const Duration(hours: 6));
            expect(home.server.reads, 2);
            await home.wait(const Duration(minutes: 1));
            expect(home.server.reads, 3);
          }));

  testWidgets(
      'a zone that the phone reports late keeps the data and moves midnight',
      (tester) => _run(tester, _quietAt(_exampleTime), (home) async {
            home.zone.state = 'Asia/Karachi';
            expect(home.state.home, isNotNull);
            await home.wait(const Duration(hours: 3));
            expect(home.server.reads, 2);
          }));

  testWidgets(
      'nothing is loaded or left running after Home is gone',
      (tester) => _run(tester, homeExample('student-live'), (home) async {
            home.notify();
            await home.wait(const Duration(seconds: 1));
            home.notify();
            home.container.dispose();
            await tester.pump(const Duration(minutes: 5));
            expect(home.server.reads, 2);
          }));

  testWidgets(
      'a failure keeps the last data and says so, until a load works',
      (tester) => _run(tester, homeExample('student-normal'), (home) async {
            home.server.answer = null;
            await home.load();
            expect(home.state.home?.learning, isNotNull);
            expect(home.state.hasFailed, isTrue);

            home.server.answer = homeExample('student-normal');
            await home.load();
            expect(home.state.hasFailed, isFalse);
          }));

  testWidgets(
      'a first failure has no data, and trying again shows it loading',
      (tester) => _run(tester, null, (home) async {
            expect(home.state.home, isNull);
            expect(home.state.hasFailed, isTrue);

            home.server.answer = homeExample('student-normal');
            unawaited(home.controller.load());
            expect(home.state.hasFailed, isFalse);
            await home.wait(Duration.zero);
            expect(home.state.home, isNotNull);
          }));

  testWidgets(
      'the time goes on from the answer of the server',
      (tester) => _run(tester, homeExample('student-normal'), (home) async {
            expect(home.time, _exampleTime);
            await home.wait(const Duration(minutes: 7));
            expect(home.time, _exampleTime.add(const Duration(minutes: 7)));

            home.server.answer = null;
            await home.load();
            expect(home.time, _exampleTime.add(const Duration(minutes: 7)),
                reason: 'a failure does not start the time again');
          }));

  testWidgets(
      'another account does not see the previous one',
      (tester) => _run(tester, homeExample('student-normal'), (home) async {
            home.server.answer = homeExample('staff-quiet');
            home.auth.becomeAuthenticated('other');
            expect(home.state.home, isNull);
            await home.wait(const Duration(milliseconds: 10));
            expect(home.state.home?.learning, isNull);
            expect(home.state.home?.circles, isNotNull);
          }));
}

final _zoneProvider = StateNotifierProvider<StateController<String>, String>(
    (_) => throw UnimplementedError());

/// An answer without a session, sent at [moment].
Map<String, dynamic> _quietAt(DateTime moment) {
  final answer = homeExample('staff-quiet')
    ..['generated_at'] = moment.toIso8601String();
  (answer['circles'] as Map).remove('session');
  return answer;
}

/// Runs [body] with a visible Home that has loaded [answer] once.
Future<void> _run(
  WidgetTester tester,
  Map<String, dynamic>? answer,
  Future<void> Function(_Home home) body, {
  String timezone = 'Africa/Cairo',
}) async {
  final home = _Home(tester, answer, timezone);
  await home.wait(Duration.zero);
  await body(home);
  home.container.dispose();
}

class _Home {
  _Home(this._tester, Map<String, dynamic>? answer, String timezone)
      : server = HomeServer(answer),
        zone = StateController(timezone) {
    container.listen(homeProvider, (_, __) {});
    setVisible(true);
  }

  final WidgetTester _tester;
  final HomeServer server;
  final StateController<String> zone;

  late final _start = _tester.binding.clock.now();
  final auth = StubAuthNotifier(
      initialState: const AuthState(
          status: AuthStatus.authenticated, sessionId: 'session'));

  late final container = ProviderContainer(overrides: [
    authControllerProvider.overrideWith((_) => auth),
    dioProvider.overrideWithValue(server.dio),
    progressCredentialsProvider
        .overrideWithValue(() async => (token: 'token', sessionId: 'session')),
    homeStopwatchProvider.overrideWithValue(() => _elapsed),
    viewerTimeZoneProvider.overrideWith((ref) => ref.watch(_zoneProvider)),
    _zoneProvider.overrideWith((_) => zone),
  ]);

  // Not zero at first, like an app that has been open for a while.
  Duration get _elapsed =>
      const Duration(hours: 5) + _tester.binding.clock.now().difference(_start);
  DateTime get time => state.serverTime(_elapsed);
  HomeState get state => container.read(homeProvider);
  HomeController get controller => container.read(homeProvider.notifier);

  Future<void> load() {
    unawaited(controller.load());
    return wait(Duration.zero);
  }

  void setVisible(bool isVisible) =>
      container.read(homeVisibleProvider.notifier).state = isVisible;

  void notify() => container
      .read(notificationEventsProvider)
      .add(const NotificationRealtimeEvent(unreadCount: 1));

  void reconnect() => container
      .read(notificationEventsProvider)
      .add(const NotificationRealtimeEvent.reconnected());

  Future<void> wait(Duration duration) async {
    await _tester.pump(duration);
    await _tester.pump();
  }
}
