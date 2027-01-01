import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/home/data/home_api_client.dart';
import 'package:halaqaty_mobile/features/home/domain/home_models.dart';
import 'package:halaqaty_mobile/features/notifications/application/notification_history_controller.dart';
import 'package:halaqaty_mobile/features/notifications/domain/notification_models.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';
import 'package:halaqaty_mobile/features/scheduling/application/calendar_controller.dart';
import 'package:timezone/timezone.dart' as tz;

/// A burst of notices causes at most one load in this time (FR-006).
const _noticePause = Duration(seconds: 10);

/// How often Home asks while a session is live, because only its participants
/// are told that it ended, and while a start or an end could not be loaded.
const _recheckAfter = Duration(minutes: 1);

/// Time that only passes: unlike the device's clock, nobody can change it while
/// Home is open. Tests inject it.
final homeStopwatchProvider = Provider<Duration Function()>((_) {
  final stopwatch = Stopwatch()..start();
  return () => stopwatch.elapsed;
});

/// Whether Home is on screen: its tab is open, no page covers it, and the app
/// is in front.
final homeVisibleProvider = StateProvider.autoDispose<bool>((_) => false);

class HomeState {
  const HomeState({
    this.home,
    this.hasFailed = false,
    this.receivedAt = Duration.zero,
  });

  /// The last answer, which stays after a failure.
  final Home? home;

  /// Whether the last load failed.
  final bool hasFailed;

  /// What the stopwatch said when [home] arrived.
  final Duration receivedAt;

  /// The server's time when the stopwatch says [elapsed], once Home has loaded.
  DateTime serverTime(Duration elapsed) =>
      home!.generatedAt.add(elapsed - receivedAt);
}

/// Loads Home whenever it may have changed while it is visible (FR-006).
class HomeController extends StateNotifier<HomeState> {
  HomeController(this._fetch,
      {required Duration Function() elapsed, required String timezone})
      : _elapsed = elapsed,
        _timezone = timezone,
        super(const HomeState());

  final Future<Home> Function() _fetch;
  final Duration Function() _elapsed;
  String _timezone;

  bool _isVisible = false;
  Timer? _recheck;
  Timer? _pause;
  bool _hasNewNotice = false;
  Future<void>? _loading;
  bool _asksAgain = false;

  /// The zone whose midnight changes the day. The phone may report it only
  /// after the first load.
  set timezone(String zone) {
    _timezone = zone;
    _scheduleRecheck();
  }

  void setVisible(bool isVisible) {
    if (isVisible == _isVisible) return;
    _isVisible = isVisible;
    if (isVisible) {
      unawaited(load());
      return;
    }
    // The next appearance loads anyway.
    _recheck?.cancel();
    _pause?.cancel();
    _pause = null;
    _hasNewNotice = false;
  }

  void onNotificationEvent(NotificationRealtimeEvent event) {
    if (!_isVisible) return;
    if (event.isReconnectSignal) {
      unawaited(load());
    } else if (_pause != null) {
      _hasNewNotice = true;
    } else {
      _loadForNotice();
    }
  }

  void _loadForNotice() {
    _hasNewNotice = false;
    _pause = Timer(_noticePause, () {
      _pause = null;
      if (_hasNewNotice) _loadForNotice();
    });
    unawaited(load());
  }

  /// Completes with the newest answer. A load asked for during another runs
  /// after it, because the first may be older than what caused the second.
  Future<void> load() {
    if (_loading case final loading?) {
      _asksAgain = true;
      return loading;
    }
    return _loading = _loadUntilCurrent().whenComplete(() => _loading = null);
  }

  Future<void> _loadUntilCurrent() async {
    if (state.home == null) state = const HomeState();
    do {
      _asksAgain = false;
      await _loadOnce();
    } while (_asksAgain && mounted);
  }

  Future<void> _loadOnce() async {
    try {
      final home = await _fetch();
      if (!mounted) return;
      state = HomeState(
        home: home,
        receivedAt: _elapsed(),
      );
    } catch (error) {
      // Whatever went wrong, Home says that it could not load and offers to
      // try again. An ended session has signed out by now.
      debugPrint('Home could not load: ${error.runtimeType}');
      if (!mounted) return;
      state = HomeState(
        home: state.home,
        hasFailed: true,
        receivedAt: state.receivedAt,
      );
    }
    _scheduleRecheck();
  }

  /// Asks again when a session of either side reaches its planned start or
  /// end, and when the person's day changes, because "today" and the counts of
  /// days change with it.
  void _scheduleRecheck() {
    _recheck?.cancel();
    final home = state.home;
    if (!_isVisible || home == null) return;
    final now = state.serverTime(_elapsed());
    final waits = [
      _until(_nextDayAfter(home.generatedAt, _timezone), now),
      for (final session in home.sessions)
        if (_untilChange(session, now) case final wait?) wait
    ];
    _recheck = Timer(waits.reduce((a, b) => a < b ? a : b), load);
  }

  static Duration? _untilChange(HomeSession session, DateTime now) {
    final edge = switch (session.state) {
      HomeSessionState.live => now.add(_recheckAfter),
      HomeSessionState.upcoming => session.startsAt,
      HomeSessionState.due => session.endsAt,
      HomeSessionState.unknown => null,
    };
    return edge == null ? null : _until(edge, now);
  }

  /// A moment that is over could not be loaded, or the server is late.
  static Duration _until(DateTime edge, DateTime now) {
    final wait = edge.difference(now);
    return wait > Duration.zero ? wait : _recheckAfter;
  }

  static DateTime _nextDayAfter(DateTime moment, String timezone) {
    final local = calendarTimeInZone(moment, timezone);
    return tz.TZDateTime(
        local.location, local.year, local.month, local.day + 1);
  }

  @override
  void dispose() {
    _recheck?.cancel();
    _pause?.cancel();
    super.dispose();
  }
}

/// The signed-in person's Home. Another account starts without data.
final homeProvider =
    StateNotifierProvider.autoDispose<HomeController, HomeState>((ref) {
  final request = ref.watch(signedInRequestProvider);
  final api = ref.watch(homeApiClientProvider);
  final controller = HomeController(() => request(api.home),
      elapsed: ref.watch(homeStopwatchProvider),
      timezone: ref.read(viewerTimeZoneProvider));
  ref.listen(viewerTimeZoneProvider, (_, zone) => controller.timezone = zone);
  final events = ref
      .watch(notificationEventsProvider)
      .stream
      .listen(controller.onNotificationEvent);
  ref.onDispose(events.cancel);
  ref.listen(
      homeVisibleProvider, (_, isVisible) => controller.setVisible(isVisible),
      fireImmediately: true);
  return controller;
});
