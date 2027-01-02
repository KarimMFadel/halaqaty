import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/identity/identity_provider.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/progress/application/assessment_controller.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_load_controller.dart';
import 'package:halaqaty_mobile/features/progress/data/progress_api_client.dart';
import 'package:halaqaty_mobile/features/progress/domain/circle_progress.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_models.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_statistics.dart';
import 'package:halaqaty_mobile/features/progress/domain/quran_divisions.dart';

/// Sections of a progress screen, in tab order.
enum ProgressTab { attendance, map, recitations, statistics }

/// What the Quran map lists: the Surahs, or the divisions of one level.
enum MapDivision {
  surah(null),
  juz(DivisionLevel.juz),
  hizb(DivisionLevel.hizb),
  rub(DivisionLevel.rub);

  const MapDivision(this.level);

  final DivisionLevel? level;
}

/// Periods of the Statistics tab.
enum StatisticsPeriod { lastWeek, thisMonth }

/// What the reader has chosen to see on a progress screen.
class ProgressView {
  const ProgressView({
    required ProgressScope scope,
    this.tab = ProgressTab.attendance,
    this.surahQuery = '',
    this.mapDivision = MapDivision.surah,
    this.divisionQuery = '',
    this.period = StatisticsPeriod.thisMonth,
    this.openedTabs = const {ProgressTab.attendance},
  }) : _scope = scope;

  final ProgressScope _scope;
  final ProgressTab tab;
  final String surahQuery;
  final MapDivision mapDivision;
  final String divisionQuery;
  final StatisticsPeriod period;

  /// Tabs whose data stays loaded while this circle is selected.
  final Set<ProgressTab> openedTabs;

  /// The student's chosen circle, or null for all of them.
  String? get circleId => _scope.circleId;

  /// Whether a teacher chose to see the student's other circles.
  bool get showsAllCircles => _scope.allCircles;

  /// Staff see attendance and rates of their own circle only.
  ProgressScope scopeOf(ProgressTab tab) => switch (tab) {
        ProgressTab.map || ProgressTab.recitations => _scope,
        ProgressTab.attendance || ProgressTab.statistics => ownCircle,
      };

  ProgressScope get ownCircle => (
        studentId: _scope.studentId,
        circleId: _scope.circleId,
        allCircles: false,
      );

  ProgressView _with({
    ProgressScope? scope,
    ProgressTab? tab,
    String? surahQuery,
    MapDivision? mapDivision,
    String? divisionQuery,
    StatisticsPeriod? period,
    Set<ProgressTab>? openedTabs,
  }) =>
      ProgressView(
        scope: scope ?? _scope,
        tab: tab ?? this.tab,
        surahQuery: surahQuery ?? this.surahQuery,
        mapDivision: mapDivision ?? this.mapDivision,
        divisionQuery: divisionQuery ?? this.divisionQuery,
        period: period ?? this.period,
        openedTabs: openedTabs ?? this.openedTabs,
      );
}

class ProgressViewController extends StateNotifier<ProgressView> {
  ProgressViewController(StudentInCircle? student)
      : super(ProgressView(scope: (
          studentId: student?.studentId,
          circleId: student?.circleId,
          allCircles: false,
        )));

  void openTab(ProgressTab tab) =>
      state = state._with(tab: tab, openedTabs: {...state.openedTabs, tab});

  /// Shows one of the signed-in student's circles, or all of them.
  void chooseCircle(String? circleId) => state = state._with(
        scope: (studentId: null, circleId: circleId, allCircles: false),
        openedTabs: {state.tab},
      );

  void showAllCircles(bool allCircles) => state = state._with(scope: (
        studentId: state._scope.studentId,
        circleId: state._scope.circleId,
        allCircles: allCircles,
      ));

  void searchSurahs(String query) => state = state._with(surahQuery: query);

  /// A number means another place at every level, so its search starts over.
  void chooseMapDivision(MapDivision division) =>
      state = state._with(mapDivision: division, divisionQuery: '');

  void searchDivisions(String query) =>
      state = state._with(divisionQuery: query);

  void choosePeriod(StatisticsPeriod period) =>
      state = state._with(period: period);
}

/// Every provider below watches this, so signing out or switching account
/// discards the previous account's choices and data.
final _accountProvider = Provider.autoDispose<String?>(
  (ref) => ref.watch(authControllerProvider.select((auth) => auth.sessionId)),
);

final progressCredentialsProvider =
    Provider<Future<ProgressCredentials> Function()>((ref) => () async {
          final sessionId = ref.read(authControllerProvider).sessionId;
          final token = await ref.read(identityProvider).token();
          if (sessionId == null || token == null || token.isEmpty) {
            throw StateError('Progress session is unavailable.');
          }
          return (token: token, sessionId: sessionId);
        });

/// Sends one request for the signed-in user. An expired session signs out.
typedef SignedInRequest = Future<T> Function<T>(
  Future<T> Function(ProgressCredentials credentials) send,
);

/// Whatever is built on this is discarded when the account changes.
final signedInRequestProvider = Provider.autoDispose<SignedInRequest>((ref) {
  ref.watch(_accountProvider);
  return <T>(send) async {
    final credentials = await ref.read(progressCredentialsProvider)();
    try {
      return await send(credentials);
    } on DioException catch (error) {
      final isCurrentAccount =
          ref.read(authControllerProvider).sessionId == credentials.sessionId;
      if (error.response?.statusCode == 401 && isCurrentAccount) {
        await ref.read(authControllerProvider.notifier).logout();
      }
      rethrow;
    }
  };
});

typedef _ProgressRequest = Future<T> Function<T>(
  Future<T> Function(ProgressApiClient api, ProgressCredentials credentials)
      send,
);

final _requestProvider = Provider.autoDispose<_ProgressRequest>((ref) {
  final request = ref.watch(signedInRequestProvider);
  final api = ref.watch(progressApiClientProvider);
  return <T>(send) => request((credentials) => send(api, credentials));
});

/// The choices on one student's progress, or on the signed-in student's own.
final progressViewProvider = StateNotifierProvider.autoDispose
    .family<ProgressViewController, ProgressView, StudentInCircle?>(
        (ref, student) {
  ref.watch(_accountProvider);
  return ProgressViewController(student);
});

/// All circles in the student's history, from every page.
final myCirclesProvider = StateNotifierProvider.autoDispose<
    ProgressLoadController<List<CircleHistoryItem>>,
    ProgressLoadState<List<CircleHistoryItem>>>((ref) {
  final request = ref.watch(_requestProvider);
  return ProgressLoadController((_) => request((api, credentials) async {
        final circles = <CircleHistoryItem>[];
        String? cursor;
        do {
          final page = await api.myCircles(credentials, cursor: cursor);
          circles.addAll(page.content);
          cursor = page.nextCursor;
        } while (cursor != null);
        return (content: circles, nextCursor: null);
      }));
});

/// True once the server refused staff one student. Every open screen of that
/// student then drops its data.
final studentAccessLostProvider =
    StateProvider.autoDispose.family<bool, StudentInCircle>((ref, student) {
  ref.watch(_accountProvider);
  return false;
});

/// Loads one section of [scope], and follows a change in staff access.
ProgressLoadController<T> _loadSection<T>(
  Ref ref,
  ProgressScope scope,
  Future<ProgressPage<T>> Function(
    ProgressApiClient api,
    ProgressCredentials credentials,
    String? cursor,
  ) fetch,
) {
  final request = ref.watch(_requestProvider);
  final controller = ProgressLoadController<T>((cursor) =>
      request((api, credentials) => fetch(api, credentials, cursor)));
  final (:studentId, :circleId, allCircles: _) = scope;
  if (studentId == null || circleId == null) return controller;

  final student = (circleId: circleId, studentId: studentId);
  final lost = studentAccessLostProvider(student);
  controller.addListener((state) {
    if (state.failure != ProgressFailure.unavailable || ref.read(lost)) return;
    if (scope.allCircles) {
      // Only the teacher role may be gone: return to this circle, and ask the
      // server what is still allowed there.
      ref.read(progressViewProvider(student).notifier).showAllCircles(false);
      _reload(
          ref,
          quranMapProvider(
              (studentId: studentId, circleId: circleId, allCircles: false)));
    } else {
      ref.read(lost.notifier).state = true;
      _reload(ref, circleProgressProvider(circleId));
    }
  }, fireImmediately: false);
  ref.listen(lost, (_, isLost) {
    if (isLost) controller.clear();
  });
  return controller;
}

typedef _SectionProvider<T> = AutoDisposeStateNotifierProvider<
    ProgressLoadController<T>, ProgressLoadState<T>>;

/// Refreshes a section only if some screen still holds it.
void _reload<T>(Ref ref, _SectionProvider<T> section) {
  if (ref.exists(section)) unawaited(ref.read(section.notifier).reload());
}

/// Wraps content that has no further pages.
Future<ProgressPage<T>> _single<T>(Future<T> content) async =>
    (content: await content, nextCursor: null);

typedef SessionsRequest = ({ProgressScope scope, bool practicedOnly});

/// What [student] did in the latest sessions of their circle, for its staff.
SessionsRequest sessionsOf(StudentInCircle student) => (
      scope: (
        studentId: student.studentId,
        circleId: student.circleId,
        allCircles: false,
      ),
      practicedOnly: false,
    );

final sessionsProvider = StateNotifierProvider.autoDispose.family<
    ProgressLoadController<List<SessionHistoryItem>>,
    ProgressLoadState<List<SessionHistoryItem>>,
    SessionsRequest>(
  (ref, sessions) => _loadSection(
    ref,
    sessions.scope,
    (api, credentials, cursor) => api.sessions(
      credentials,
      sessions.scope,
      practicedOnly: sessions.practicedOnly,
      cursor: cursor,
    ),
  ),
);

final quranMapProvider = StateNotifierProvider.autoDispose.family<
    ProgressLoadController<QuranMapData>,
    ProgressLoadState<QuranMapData>,
    ProgressScope>((ref, scope) {
  final controller = _loadSection(ref, scope,
      (api, credentials, _) => _single(api.quranMap(credentials, scope)));
  final circleId = scope.circleId;
  if (scope.studentId == null || circleId == null) return controller;
  controller.addListener((state) {
    final map = state.pages.lastOrNull;
    final circle = circleProgressProvider(circleId);
    if (map == null || state.isLoading || !ref.exists(circle)) return;
    final summary = ref.read(circle).pages.lastOrNull;
    // Staff access ended or returned since the circle was listed.
    if (summary != null && summary.accessUntil != map.accessUntil) {
      _reload(ref, circle);
    }
  }, fireImmediately: false);
  return controller;
});

typedef DivisionsRequest = ({ProgressScope scope, DivisionLevel level});

final divisionCoverageProvider = StateNotifierProvider.autoDispose.family<
    ProgressLoadController<List<DivisionCoverage>>,
    ProgressLoadState<List<DivisionCoverage>>,
    DivisionsRequest>(
  (ref, divisions) => _loadSection(
    ref,
    divisions.scope,
    (api, credentials, _) => _single(
        api.divisionCoverage(credentials, divisions.scope, divisions.level)),
  ),
);

/// Where the divisions start and end. This never changes, so one answer serves
/// until the account does.
final quranDivisionsProvider = StateNotifierProvider.autoDispose<
    ProgressLoadController<QuranDivisions>,
    ProgressLoadState<QuranDivisions>>((ref) {
  final request = ref.watch(_requestProvider);
  return ProgressLoadController((_) => request((api, credentials) async {
        final divisions = await api.quranDivisions(credentials);
        ref.keepAlive();
        return (content: divisions, nextCursor: null);
      }));
});

typedef SurahRequest = ({ProgressScope scope, int surahId});

final surahProvider = StateNotifierProvider.autoDispose.family<
    ProgressLoadController<SurahDetail>,
    ProgressLoadState<SurahDetail>,
    SurahRequest>(
  (ref, surah) => _loadSection(
    ref,
    surah.scope,
    (api, credentials, cursor) => api.surah(credentials, surah.scope,
        surahId: surah.surahId, cursor: cursor),
  ),
);

/// Both periods of the Statistics tab.
///
/// The server names the last day first: the student's current day, or the day
/// former staff left. This device may be on another day, so its clock is not
/// used.
final statisticsProvider = StateNotifierProvider.autoDispose.family<
    ProgressLoadController<StatisticsPeriods>,
    ProgressLoadState<StatisticsPeriods>,
    ProgressScope>((ref, scope) {
  final controller = _loadSection(ref, scope, (api, credentials, _) async {
    final latest = await api.statistics(credentials, scope, period: 'week');
    final lastDay = latest.days.to;
    final [lastWeek, thisMonth] = await Future.wait([
      api.statistics(credentials, scope,
          period: 'week', days: lastWeekBefore(lastDay)),
      api.statistics(credentials, scope,
          period: 'month', days: monthThrough(lastDay)),
    ]);
    return (
      content: (lastWeek: lastWeek, thisMonth: thisMonth),
      nextCursor: null,
    );
  });
  if (scope.studentId == null) return controller;
  controller.addListener((state) {
    final map = quranMapProvider(scope);
    if (state.pages.isEmpty || !ref.exists(map)) return;
    // Statistics do not say whether staff access ended; the map does. One that
    // is still loading will be current.
    if (!ref.read(map).isLoading) _reload(ref, map);
  }, fireImmediately: false);
  return controller;
});

/// A circle's students, for its staff.
final circleProgressProvider = StateNotifierProvider.autoDispose.family<
    ProgressLoadController<CircleProgress>,
    ProgressLoadState<CircleProgress>,
    String>((ref, circleId) {
  final request = ref.watch(_requestProvider);
  return ProgressLoadController((_) => request((api, credentials) =>
      _single(api.circleProgress(credentials, circleId))));
});

final surahInsightsProvider = StateNotifierProvider.autoDispose.family<
    ProgressLoadController<List<SurahInsight>>,
    ProgressLoadState<List<SurahInsight>>,
    String>((ref, circleId) {
  final request = ref.watch(_requestProvider);
  return ProgressLoadController((_) => request(
      (api, credentials) => _single(api.surahInsights(credentials, circleId))));
});

final formerCirclesProvider = StateNotifierProvider.autoDispose<
    ProgressLoadController<List<FormerCircle>>,
    ProgressLoadState<List<FormerCircle>>>((ref) {
  final request = ref.watch(_requestProvider);
  return ProgressLoadController((_) =>
      request((api, credentials) => _single(api.formerCircles(credentials))));
});

/// Filters a circle's students by name.
final studentQueryProvider =
    StateProvider.autoDispose.family<String, String>((ref, circleId) {
  ref.watch(_accountProvider);
  return '';
});

typedef AssessedSurah = ({StudentInCircle student, int surahId});

final assessmentProvider = StateNotifierProvider.autoDispose
    .family<AssessmentController, AssessmentState, AssessedSurah>((ref, surah) {
  final request = ref.watch(_requestProvider);
  final (:student, :surahId) = surah;
  KeepAliveLink? unanswered;
  return AssessmentController(
    send: (outcome, idempotencyKey) => request((api, credentials) => api.assess(
          credentials,
          student,
          surahId: surahId,
          outcome: outcome,
          idempotencyKey: idempotencyKey,
        )),
    // Leaving the screen does not drop a decision that may be saved. Switching
    // account still rebuilds this provider.
    onUnansweredChanged: (isUnanswered) {
      unanswered?.close();
      unanswered = isUnanswered ? ref.keepAlive() : null;
    },
    refresh: () {
      for (final allCircles in [false, true]) {
        final scope = (
          studentId: student.studentId,
          circleId: student.circleId,
          allCircles: allCircles,
        );
        _reload(ref, surahProvider((scope: scope, surahId: surahId)));
        _reload(ref, quranMapProvider(scope));
      }
    },
  );
});

final myRecitationProvider = StateNotifierProvider.autoDispose.family<
    ProgressLoadController<Recitation>,
    ProgressLoadState<Recitation>,
    String>((ref, recitationId) {
  final request = ref.watch(_requestProvider);
  return ProgressLoadController((_) => request((api, credentials) =>
      _single(api.myRecitation(credentials, recitationId))));
});
