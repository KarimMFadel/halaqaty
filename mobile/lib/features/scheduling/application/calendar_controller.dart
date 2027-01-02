import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/phone_time_zone.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/scheduling/data/calendar_api_client.dart';
import 'package:halaqaty_mobile/features/scheduling/data/schedule_api_client.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

enum CalendarStatus { loading, ready, error }

class CalendarState {
  const CalendarState({
    this.status = CalendarStatus.loading,
    this.month,
    this.selectedDay,
    this.items = const [],
    this.warnings = const [],
    this.error,
    this.startingKey,
  });

  final CalendarStatus status;
  final DateTime? month;

  /// Day of [month] that filters the list, or null for the whole month.
  final int? selectedDay;
  final List<CalendarItem> items;
  final List<CalendarWarning> warnings;
  final CalendarFailure? error;

  /// The occurrence being started, while its start is sent.
  final String? startingKey;

  CalendarState copyWith({
    CalendarStatus? status,
    DateTime? month,
    int? selectedDay,
    bool clearSelectedDay = false,
    List<CalendarItem>? items,
    List<CalendarWarning>? warnings,
    CalendarFailure? error,
    bool clearError = false,
    String? startingKey,
    bool clearStartingKey = false,
  }) =>
      CalendarState(
        status: status ?? this.status,
        month: month ?? this.month,
        selectedDay:
            clearSelectedDay ? null : (selectedDay ?? this.selectedDay),
        items: items ?? this.items,
        warnings: warnings ?? this.warnings,
        error: clearError ? null : (error ?? this.error),
        startingKey:
            clearStartingKey ? null : (startingKey ?? this.startingKey),
      );
}

enum CalendarFailure {
  network,
  permission,
  conflict,

  /// The server refused a start before the session's start time.
  tooEarly,
  unknown,
}

typedef CalendarCredentials = ({String token, String sessionId});

bool _timeZonesInitialized = false;

void initializeCalendarTimeZones() {
  if (_timeZonesInitialized) return;
  tz_data.initializeTimeZones();
  _timeZonesInitialized = true;
}

tz.TZDateTime calendarTimeInZone(DateTime instant, String timezone) {
  initializeCalendarTimeZones();
  return tz.TZDateTime.from(instant.toUtc(), tz.getLocation(timezone));
}

class CalendarController extends StateNotifier<CalendarState> {
  CalendarController(
    this._api,
    this._credentials, {
    required String timezone,
    DateTime Function()? now,
    Future<void> Function()? logout,
  })  : _timezone = timezone,
        _now = now ?? DateTime.now,
        _logout = logout ?? _noop,
        super(const CalendarState());

  final CalendarApiClient _api;
  final Future<CalendarCredentials> Function() _credentials;
  String _timezone;

  /// The IANA zone that places the listed times on a day and a clock.
  String get timezone => _timezone;

  /// Shows the same items in another zone, without loading them again.
  set timezone(String zone) {
    if (zone == _timezone) return;
    _timezone = zone;
    state = state.copyWith();
  }

  final DateTime Function() _now;
  final Future<void> Function() _logout;

  static Future<void> _noop() async {}

  Future<void> load() async {
    final month = state.month ?? _currentMonth();
    await _loadMonth(month);
  }

  Future<void> previousMonth() async {
    final month = state.month ?? _currentMonth();
    await _loadMonth(DateTime(month.year, month.month - 1));
  }

  Future<void> nextMonth() async {
    final month = state.month ?? _currentMonth();
    await _loadMonth(DateTime(month.year, month.month + 1));
  }

  /// Shows one day, or the whole month when [day] is null or already chosen.
  void selectDay(int? day) => state = state.copyWith(
        selectedDay: day,
        clearSelectedDay: day == null || day == state.selectedDay,
      );

  /// Whether staff may start planned session [item] from the calendar:
  /// it is planned, not cancelled, and its start minute has come but not its
  /// end (Karim, 2026-12-23), so a session is never started early.
  bool canStartOccurrence(CalendarItem item) {
    if (!_mayStart(item)) return false;
    final now = _now();
    return !now.isBefore(item.startsAt) && now.isBefore(item.endsAt);
  }

  static bool _mayStart(CalendarItem item) =>
      (_isOccurrence(item) || _isOneOff(item)) &&
      item.state == 'scheduled' &&
      (item.viewerRole == 'teacher' || item.viewerRole == 'supervisor');

  static bool _isOccurrence(CalendarItem item) =>
      item.scheduleId != null && item.originalLocalDate != null;

  static bool _isOneOff(CalendarItem item) =>
      item.scheduleId == null && item.sessionId != null;

  Timer? _startWindowTimer;

  /// Shows or hides Start when the next start or end minute of a listed
  /// occurrence comes, without a refresh. It wakes at least once a minute, so
  /// a changed device clock is noticed.
  void _watchStartWindows() {
    _startWindowTimer?.cancel();
    final now = _now();
    DateTime? next;
    for (final item in state.items.where(_mayStart)) {
      for (final edge in [item.startsAt, item.endsAt]) {
        if (edge.isAfter(now) && (next == null || edge.isBefore(next))) {
          next = edge;
        }
      }
    }
    if (next == null) return;
    final wait = next.difference(now);
    const most = Duration(minutes: 1);
    _startWindowTimer = Timer(wait < most ? wait : most, () {
      if (!mounted) return;
      if (!_now().isBefore(next!)) state = state.copyWith();
      _watchStartWindows();
    });
  }

  @override
  void dispose() {
    _startWindowTimer?.cancel();
    super.dispose();
  }

  /// Starts planned session [item] and returns its live session ID, or
  /// the failure. A retry of the same occurrence reuses its idempotency key.
  Future<({String? sessionId, CalendarFailure? failure})> startOccurrence(
      CalendarItem item) async {
    if (state.startingKey != null) return (sessionId: null, failure: null);
    state = state.copyWith(startingKey: item.occurrenceKey);
    try {
      final credentials = await _credentials();
      if (_isOneOff(item)) {
        final plannedSessionId = item.sessionId!;
        await _api.startOneOff(
          token: credentials.token,
          sessionId: credentials.sessionId,
          plannedSessionId: plannedSessionId,
        );
        return (sessionId: plannedSessionId, failure: null);
      }
      final key = _startKeys[item.occurrenceKey] ??=
          'occurrence-start-${DateTime.now().toUtc().microsecondsSinceEpoch}-${++_startKeyCounter}';
      final sessionId = await _api.startOccurrence(
        token: credentials.token,
        sessionId: credentials.sessionId,
        circleId: item.circleId,
        scheduleId: item.scheduleId!,
        localDate: item.originalLocalDate!,
        idempotencyKey: key,
      );
      _startKeys.remove(item.occurrenceKey);
      return (sessionId: sessionId, failure: null);
    } catch (error) {
      if (error is DioException && error.response?.statusCode == 401) {
        await _logout();
      }
      final status = error is DioException ? error.response?.statusCode : null;
      final failure = status == 409 &&
              _errorCode(error as DioException) == 'ERR_SESSION_TOO_EARLY'
          ? CalendarFailure.tooEarly
          : status == 404 || status == 409
              ? CalendarFailure.conflict
              : _failure(error);
      return (sessionId: null, failure: failure);
    } finally {
      if (mounted) state = state.copyWith(clearStartingKey: true);
    }
  }

  final _startKeys = <String, String>{};
  static int _startKeyCounter = 0;

  /// Today in the viewer's own time zone.
  DateTime get today => calendarTimeInZone(_now(), timezone);

  /// The current instant; tests inject it.
  DateTime now() => _now();

  DateTime _currentMonth() {
    final localNow = today;
    return DateTime(localNow.year, localNow.month);
  }

  Future<void> _loadMonth(DateTime month) async {
    final requestedMonth = DateTime(month.year, month.month);
    final sameMonth =
        state.month?.year == month.year && state.month?.month == month.month;
    state = state.copyWith(
      status: CalendarStatus.loading,
      month: requestedMonth,
      clearSelectedDay: !sameMonth,
      items: sameMonth ? state.items : const [],
      warnings: sameMonth ? state.warnings : const [],
      clearError: true,
    );
    try {
      final credentials = await _credentials();
      final result = await _api.getMonth(
        token: credentials.token,
        sessionId: credentials.sessionId,
        month: month,
      );
      state = state.copyWith(
        status: CalendarStatus.ready,
        items: result.items,
        warnings: result.warnings,
        clearError: true,
      );
      _watchStartWindows();
    } catch (error) {
      if (error is DioException && error.response?.statusCode == 401) {
        await _logout();
      }
      state = state.copyWith(
        status: CalendarStatus.error,
        error: _failure(error),
      );
    }
  }

  static Object? _errorCode(DioException error) {
    final body = error.response?.data;
    final envelope = body is Map ? body['error'] : null;
    return envelope is Map ? envelope['code'] : null;
  }

  CalendarFailure _failure(Object error) {
    if (error is DioException) {
      final code = error.response?.statusCode;
      if (code == 401 || code == 403 || code == 404) {
        return CalendarFailure.permission;
      }
      if (code == null) return CalendarFailure.network;
    }
    return CalendarFailure.unknown;
  }
}

/// The server stores this until a person chooses a zone, and the zone menu
/// does not offer it, so it means that none was chosen.
const unchosenTimeZone = 'UTC';

const _areas = {
  'Africa',
  'America',
  'Asia',
  'Atlantic',
  'Australia',
  'Europe',
  'Indian',
  'Pacific',
};

/// Every zone a person can choose: those that name a place, not `GMT` or `UTC`.
final Set<String> cityTimeZones = () {
  initializeCalendarTimeZones();
  return tz.timeZoneDatabase.locations.keys
      .where((zone) => _areas.contains(zone.split('/').first))
      .toSet();
}();

/// The phone's own zone when a person could choose it, or else null.
final phoneCityTimeZoneProvider = Provider<String?>((ref) {
  final phone = ref.watch(phoneTimeZoneProvider).valueOrNull;
  return cityTimeZones.contains(phone) ? phone : null;
});

/// The IANA zone that shows times to the signed-in user: the one they chose,
/// or else the phone's own (FR-006). It never changes the stored zone.
final viewerTimeZoneProvider = Provider<String>((ref) {
  final stored = ref.watch(authControllerProvider
      .select((auth) => auth.user?.timezone ?? unchosenTimeZone));
  if (stored != unchosenTimeZone) return stored;
  final phone = ref.watch(phoneTimeZoneProvider).valueOrNull;
  initializeCalendarTimeZones();
  return tz.timeZoneDatabase.locations.containsKey(phone) ? phone! : stored;
});

final calendarControllerProvider =
    StateNotifierProvider.autoDispose<CalendarController, CalendarState>((ref) {
  // Not the whole state: a user that loads late would drop the loaded month.
  ref.watch(authControllerProvider.select((auth) => auth.sessionId));
  final controller = CalendarController(
    ref.watch(calendarApiClientProvider),
    () async {
      final firebaseUser = ref.read(firebaseAuthProvider).currentUser;
      final sessionId = ref.read(authControllerProvider).sessionId;
      if (firebaseUser == null || sessionId == null) {
        throw StateError('Calendar session is unavailable.');
      }
      final token = await firebaseUser.getIdToken();
      if (token == null || token.isEmpty) {
        throw StateError('Calendar session is unavailable.');
      }
      return (token: token, sessionId: sessionId);
    },
    timezone: ref.read(viewerTimeZoneProvider),
    logout: () => ref.read(authControllerProvider.notifier).logout(),
  );
  // The phone reports its zone a moment later. A rebuilt controller would lose
  // the loaded month, so the open one follows.
  ref.listen(viewerTimeZoneProvider, (_, zone) => controller.timezone = zone);
  return controller;
});

class OneOffState {
  const OneOffState({
    this.isSaving = false,
    this.failure,
    this.overlapWarnings = const [],
  });

  final bool isSaving;
  final CalendarFailure? failure;
  final List<CalendarWarning> overlapWarnings;
}

class OneOffController extends StateNotifier<OneOffState> {
  OneOffController(this._api, this._credentials, this.circleId,
      {Future<void> Function()? logout})
      : _logout = logout ?? CalendarController._noop,
        super(const OneOffState());

  final CalendarApiClient _api;
  final Future<CalendarCredentials> Function() _credentials;
  final String circleId;
  final Future<void> Function() _logout;
  String? _pendingPayload;
  String? _pendingKey;
  static int _keyCounter = 0;

  Future<bool> create(SchedulePlanInput plan,
          {bool confirmOverlaps = false,
          List<String> confirmedWarningIDs = const []}) =>
      _save(
        jsonEncode(plan.toJson()),
        (credentials, key) => _api.createOneOff(
          token: credentials.token,
          sessionId: credentials.sessionId,
          circleId: circleId,
          plan: plan,
          idempotencyKey: key,
          confirmOverlaps: confirmOverlaps,
          confirmedWarningIDs: confirmedWarningIDs,
        ),
      );

  /// Replaces the plan of the unstarted one-off [item].
  Future<bool> change(CalendarItem item, SchedulePlanInput plan,
          {bool confirmOverlaps = false,
          List<String> confirmedWarningIDs = const []}) =>
      _save(
        jsonEncode({'change': item.sessionId, 'plan': plan.toJson()}),
        (credentials, key) => _api.changeOneOff(
          token: credentials.token,
          sessionId: credentials.sessionId,
          plannedSessionId: item.sessionId!,
          expectedVersion: item.version!,
          idempotencyKey: key,
          plan: plan,
          confirmOverlaps: confirmOverlaps,
          confirmedWarningIDs: confirmedWarningIDs,
        ),
      );

  /// Cancels the unstarted one-off [item].
  Future<bool> cancel(CalendarItem item) => _save(
        jsonEncode({'cancel': item.sessionId}),
        (credentials, key) => _api.changeOneOff(
          token: credentials.token,
          sessionId: credentials.sessionId,
          plannedSessionId: item.sessionId!,
          expectedVersion: item.version!,
          idempotencyKey: key,
          cancelled: true,
        ),
      );

  /// Sends one write, reusing its idempotency key while the same [payload]
  /// is retried.
  Future<bool> _save(
    String payload,
    Future<CalendarItem> Function(CalendarCredentials, String key) send,
  ) async {
    state = const OneOffState(isSaving: true);
    try {
      final credentials = await _credentials();
      if (_pendingPayload != payload) {
        _pendingPayload = payload;
        _pendingKey =
            'one-off-${DateTime.now().toUtc().microsecondsSinceEpoch}-${++_keyCounter}';
      }
      await send(credentials, _pendingKey!);
      _pendingPayload = null;
      _pendingKey = null;
      state = const OneOffState();
      return true;
    } catch (error) {
      if (error is DioException && error.response?.statusCode == 401) {
        await _logout();
      }
      final failure = error is DioException && error.response?.statusCode == 403
          ? CalendarFailure.permission
          : error is DioException && error.response?.statusCode == 409
              ? CalendarFailure.conflict
              : error is DioException && error.response?.statusCode == null
                  ? CalendarFailure.network
                  : CalendarFailure.unknown;
      state = OneOffState(
        failure: failure,
        overlapWarnings:
            error is DioException && error.response?.statusCode == 409
                ? calendarWarningsFromConflict(error.response?.data)
                : const [],
      );
      return false;
    }
  }
}

final oneOffControllerProvider = StateNotifierProvider.autoDispose
    .family<OneOffController, OneOffState, String>((ref, circleId) {
  return OneOffController(
    ref.watch(calendarApiClientProvider),
    () async {
      final firebaseUser = ref.read(firebaseAuthProvider).currentUser;
      final sessionId = ref.read(authControllerProvider).sessionId;
      if (firebaseUser == null || sessionId == null) {
        throw StateError('Calendar session is unavailable.');
      }
      final token = await firebaseUser.getIdToken();
      if (token == null || token.isEmpty) {
        throw StateError('Calendar session is unavailable.');
      }
      return (token: token, sessionId: sessionId);
    },
    circleId,
    logout: () => ref.read(authControllerProvider.notifier).logout(),
  );
});
