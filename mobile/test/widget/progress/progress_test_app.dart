import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/core/quran/quran_surahs.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';
import 'package:halaqaty_mobile/features/progress/presentation/circle_progress_screen.dart';
import 'package:halaqaty_mobile/features/progress/presentation/former_circles_screen.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_routes.dart';

import '../../helpers/fake_excuse_server.dart';
import '../../helpers/halaqaty_test_app.dart';
import '../../helpers/stub_auth_notifier.dart';

export '../../helpers/fake_excuse_server.dart';

/// Stands in for the progress API at the HTTP boundary.
class FakeProgressServer {
  final requests = <RequestOptions>[];

  /// Overrides the default response. Return JSON, an HTTP status to fail with,
  /// a future of either, or null to keep the default. Throw to lose the
  /// connection.
  FutureOr<Object?> Function(RequestOptions request)? onRequest;

  List<Json> circles = [
    circleJson('fajr', 'حلقة الفجر'),
    circleJson('rahma', 'حلقة الرحمة', active: false),
  ];
  List<Json> sessions = [];
  Map<int, Json> surahs = {};
  List<Json> recitations = [];

  /// Covered Ayahs by division number, the same for every level.
  Map<int, int> coveredInDivision = {};

  /// What the signed-in student prepares, by circle.
  List<Json> myAssignments = [];

  /// The open parts of circle `fajr`'s current students.
  Map<String, List<Json>> assignments = {'ahmad': []};

  /// Circle `fajr` as its staff see it.
  List<Json> students = [studentJson('ahmad', 'أحمد محمد')];
  List<Json> insights = [];
  List<Json> formerCircles = [];
  List<Json> assessments = [];

  /// True for a current teacher only.
  bool canAssess = false;
  bool isAssessmentSuggested = false;

  /// Set for former staff.
  String? accessUntil;

  /// The student's current day, or the day former staff left.
  String lastDay = '2026-12-19';

  /// The student's private requests, which share this app's connection.
  final excuses = FakeExcuseServer();

  Iterable<RequestOptions> requestsTo(String path) =>
      requests.where((request) => request.path == path);

  Dio get dio => Dio()
    ..interceptors.add(InterceptorsWrapper(onRequest: (options, handler) async {
      requests.add(options);
      final Object body;
      try {
        body = await onRequest?.call(options) ??
            (options.path.contains('excuse-requests')
                ? excuses.answer(options)
                : _defaultResponse(options));
      } on Exception {
        handler.reject(DioException.connectionError(
            requestOptions: options, reason: 'offline'));
        return;
      }
      if (body is int) {
        handler.reject(DioException.badResponse(
          statusCode: body,
          requestOptions: options,
          response: Response(requestOptions: options, statusCode: body),
        ));
        return;
      }
      handler.resolve(Response<Json>(
          requestOptions: options, statusCode: 200, data: body as Json));
    }));

  Object _defaultResponse(RequestOptions options) {
    final id = options.path.split('/').last;
    const studentPath = '/circles/fajr/progress/ahmad';
    return switch (options.path) {
      '/students/me/circles/history' => pageJson(circles),
      '/students/me/sessions/history' => pageJson([
          for (final session in sessions)
            if (options.queryParameters['practiced_only'] != true ||
                session['practiced'] as bool)
              session,
        ]),
      '/students/me/progress' => mapJson(surahs),
      '/students/me/progress/divisions' ||
      '$studentPath/divisions' =>
        divisionsJson(
            options.queryParameters['level'] as String, coveredInDivision),
      '/quran/divisions' => quranDivisionsJson(),
      '/students/me/progress/stats' || '$studentPath/stats' => statsJson(
          from: options.queryParameters['from_date'] as String? ?? '2026-10-03',
          to: options.queryParameters['to_date'] as String? ?? lastDay),
      '/progress/former-circles' => {'data': formerCircles},
      '/circles/fajr/progress' => {
          'circle_id': 'fajr',
          'access_until': accessUntil,
          'data': students,
        },
      '/students/me/assignments' => {'data': myAssignments},
      '/circles/fajr/assignments' => {
          'data': [
            for (final MapEntry(key: student, value: parts)
                in assignments.entries)
              {'student_id': student, 'parts': parts},
          ],
        },
      '/circles/fajr/assignments/ahmad' => _assign(options.data as Json),
      '/circles/fajr/surah-insights' => {'circle_id': 'fajr', 'data': insights},
      studentPath => {
          ...mapJson(surahs),
          'can_assess': canAssess,
          'access_until': accessUntil,
        },
      '$studentPath/sessions' => pageJson(sessions),
      _ when options.path.endsWith('/assessments') =>
        assessmentJson(outcome: (options.data as Map)['outcome'] as String),
      _ when options.path.startsWith('$studentPath/surahs/') => {
          ...surahDetailJson(surahs[int.parse(id)] ?? surahJson(int.parse(id)),
              assessments: assessments, recitations: recitations),
          'assessment_suggested': isAssessmentSuggested,
          'can_assess': canAssess,
        },
      _ when options.path.startsWith('/students/me/progress/surahs/') =>
        surahDetailJson(surahs[int.parse(id)] ?? surahJson(int.parse(id))),
      _ => recitations.where((row) => row['id'] == id).firstOrNull ?? 404,
    };
  }

  Json _assign(Json changes) {
    final parts = assignments['ahmad'] = [
      ...?assignments['ahmad']
          ?.where((open) => !changes.containsKey(open['part'])),
      for (final MapEntry(key: part, value: range) in changes.entries)
        if (range != null) partJson(part, range as Json),
    ];
    return {'student_id': 'ahmad', 'parts': parts};
  }
}

Json partJson(String part, Json range, {Json? rest}) => {
      'part': part,
      'range': range,
      if (rest != null) 'rest': rest,
      'set_at': '2026-12-16T18:00:00Z',
    };

Json rangeJson(int surah, int from, int to, {int? toSurah}) => {
      'surah_id': surah,
      'from_ayah': from,
      if (toSurah != null) 'to_surah_id': toSurah,
      'to_ayah': to,
    };

Json rateJson(int numerator, int denominator) => {
      'numerator': numerator,
      'denominator': denominator,
      'percent': denominator == 0 ? null : numerator * 100 / denominator,
    };

Json statsJson({
  required String from,
  required String to,
  (int, int) attendance = (8, 10),
  (int, int) practice = (5, 8),
  int recitedAyahs = 120,
  int excusedWithout = 1,
}) =>
    {
      'period': 'week',
      'timezone': 'Africa/Cairo',
      'from_date': from,
      'to_date': to,
      'totals': {
        'attendance': rateJson(attendance.$1, attendance.$2),
        'practice': rateJson(practice.$1, practice.$2),
        'attendance_counts': {
          'present': 6,
          'late': 1,
          'absent': 2,
          'excused_with_recitation': 1,
          'excused_without_recitation': excusedWithout,
        },
        'recited_ayahs': recitedAyahs,
        'recitation_count': 5,
      },
      'buckets': <Json>[],
    };

Json studentJson(
  String id,
  String name, {
  bool? active = true,
  (int, int) attendance = (4, 5),
  (int, int) practice = (3, 4),
  String? lastPracticedAt = '2026-12-17T17:30:00Z',
  bool? supportFlag = false,
  int? withoutRecitation = 0,
}) =>
    {
      'student_id': id,
      'display_name': name,
      'is_active_member': active,
      'attendance': rateJson(attendance.$1, attendance.$2),
      'practice': rateJson(practice.$1, practice.$2),
      'last_practiced_at': lastPracticedAt,
      'support_flag': supportFlag,
      'sessions_without_recitation': withoutRecitation,
    };

Json insightJson(int surah, {int grades = 3, int students = 2}) => {
      'surah_id': surah,
      'surah_name_arabic': surahNames[surah - 1].$1,
      'surah_name_transliterated': surahNames[surah - 1].$2,
      'weak_grade_count': grades,
      'student_count': students,
    };

Json pageJson(List<Json> rows, {String? next}) =>
    {'data': rows, 'next_cursor': next};

Json circleJson(String id, String name, {bool active = true}) => {
      'circle_id': id,
      'circle_name': name,
      'is_active_member': active,
      'attended_sessions': 1,
      'practiced_sessions': 1,
      'last_session_at': '2026-12-17T17:00:00Z',
    };

Json recitationJson(
  String id, {
  int surah = 67,
  int from = 1,
  int to = 30,
  int? toSurah,
  String type = 'revision',
  String? grade = 'excellent',
  String? notes,
  String circleName = 'حلقة الفجر',
  String completedAt = '2026-12-17T17:30:00Z',
  bool updatedAfterAccess = false,
}) =>
    {
      'id': id,
      'session_id': 'session-$id',
      'circle_id': 'fajr',
      'circle_name': circleName,
      'surah_id': surah,
      'surah_name_arabic': surahNames[surah - 1].$1,
      'surah_name_transliterated': surahNames[surah - 1].$2,
      'from_ayah': from,
      'to_ayah': to,
      if (toSurah != null) ...{
        'to_surah_id': toSurah,
        'to_surah_name_arabic': quranSurahs[toSurah - 1].nameArabic,
        'to_surah_name_transliterated':
            quranSurahs[toSurah - 1].nameTransliterated,
      },
      'type': type,
      'grade': grade,
      'notes': notes,
      'completed_at': completedAt,
      'updated_after_access': updatedAfterAccess,
    };

Json sessionJson(
  String id, {
  String? status = 'present',
  String circleName = 'حلقة الفجر',
  String startedAt = '2026-12-17T17:00:00Z',
  List<Json> recitations = const [],
}) =>
    {
      'session_id': id,
      'circle_id': 'fajr',
      'circle_name': circleName,
      'started_at': startedAt,
      'attendance_status': status,
      'attended': status == null ? null : status != 'absent',
      'practiced': recitations.isNotEmpty,
      'recitations': recitations,
    };

Json surahJson(
  int id, {
  String status = 'not_started',
  int covered = 0,
  double? percent,
  int ayahs = 286,
  bool stale = false,
  String? revisedAt,
  String revisionSource = 'recitation',
}) =>
    {
      'surah_id': id,
      'name_arabic': surahNames[id - 1].$1,
      'name_transliterated': surahNames[id - 1].$2,
      'ayah_count': ayahs,
      'status': status,
      'is_stale': stale,
      'last_revision': revisedAt == null
          ? null
          : {'at': revisedAt, 'source': revisionSource},
      'last_practiced_at': revisedAt,
      'covered_ayahs': covered,
      'coverage_percent': percent ?? covered * 100 / ayahs,
      'recitation_count': 0,
    };

Json mapJson(Map<int, Json> surahs) => {
      'student_id': 'student-1',
      'circle_id': null,
      'access_until': null,
      'can_assess': false,
      'surahs': [for (var id = 1; id <= 114; id++) surahs[id] ?? surahJson(id)],
    };

Json divisionsJson(String level, Map<int, int> covered) => {
      'level': level,
      'data': [
        for (var number = 1;
            number <= const {'juz': 30, 'hizb': 60, 'rub': 240}[level]!;
            number++)
          {
            'number': number,
            'name_arabic': level == 'juz' ? juzNames[number - 1] : null,
            'ayah_count': 200,
            'covered_ayahs': covered[number] ?? 0,
            'coverage_percent': (covered[number] ?? 0) / 2,
          },
      ],
    };

/// The first and the last Juz; the tests need no others.
Json quranDivisionsJson() => {
      'juz_names': juzNames,
      'segments': [
        for (final (surah, from, to, rub) in [
          (1, 1, 7, 1),
          (2, 1, 25, 1),
          (2, 26, 43, 2),
          (2, 44, 59, 3),
          (2, 60, 74, 4),
          (2, 75, 91, 5),
          (2, 92, 105, 6),
          (2, 106, 123, 7),
          (2, 124, 141, 8),
          for (final (index, ayahs) in _lastJuzAyahCounts.indexed)
            if (index + 78 == 100) ...[
              (100, 1, 8, 239),
              (100, 9, ayahs, 240),
            ] else
              (index + 78, 1, ayahs, _lastJuzRub(index + 78)),
        ])
          {
            'surah_id': surah,
            'surah_name_arabic': surahNames[surah - 1].$1,
            'surah_name_transliterated': surahNames[surah - 1].$2,
            'from_ayah': from,
            'to_ayah': to,
            'juz': (rub - 1) ~/ 8 + 1,
            'hizb': (rub - 1) ~/ 4 + 1,
            'rub': rub,
          },
      ],
    };

/// Ayahs of Surahs 78 to 114.
const _lastJuzAyahCounts = [
  40, 46, 42, 29, 19, 36, 25, 22, 17, 19, 26, 30, 20, 15, 21, 11, 8, 8, 19, //
  5, 8, 8, 11, 11, 8, 3, 9, 5, 4, 7, 3, 6, 3, 5, 4, 5, 6,
];

int _lastJuzRub(int surah) => switch (surah) {
      < 80 => 233,
      < 82 => 234,
      < 84 => 235,
      < 87 => 236,
      < 90 => 237,
      < 94 => 238,
      < 100 => 239,
      _ => 240,
    };

final juzNames = [
  for (var number = 1; number <= 30; number++)
    switch (number) {
      1 => 'الفاتحة',
      30 => 'عم',
      _ => 'اسم الجزء $number',
    }
];

Json surahDetailJson(
  Json surah, {
  List<Json> covered = const [],
  List<Json> assessments = const [],
  List<Json> recitations = const [],
  String? next,
}) =>
    {
      'surah': surah,
      'can_assess': false,
      'covered_ranges': covered,
      'assessment_suggested': false,
      'assessments': assessments,
      'recitations': recitations,
      'next_cursor': next,
    };

Json assessmentJson(
        {String outcome = 'memorized', String? teacherName = 'أحمد'}) =>
    {
      'id': 'assessment-1',
      'circle_id': 'fajr',
      'circle_name': 'حلقة الفجر',
      'surah_id': 2,
      'surah_name_arabic': 'البقرة',
      'surah_name_transliterated': 'Al-Baqarah',
      'outcome': outcome,
      'teacher_name': teacherName,
      'assessed_at': '2026-11-09T18:00:00Z',
    };

/// The Surahs the tests look for; the rest carry a placeholder name.
final surahNames = [
  for (var id = 1; id <= 114; id++)
    switch (id) {
      1 => ('الفاتحة', 'Al-Fatihah'),
      2 => ('البقرة', 'Al-Baqarah'),
      3 => ('آل عمران', 'Ali Imran'),
      4 => ('النساء', 'An-Nisa'),
      5 => ('المائدة', 'Al-Maidah'),
      6 => ('الأنعام', 'Al-Anam'),
      7 => ('الأعراف', 'Al-Araf'),
      8 => ('الأنفال', 'Al-Anfal'),
      9 => ('التوبة', 'At-Tawbah'),
      10 => ('يونس', 'Yunus'),
      67 => ('الملك', 'Al-Mulk'),
      78 => ('النبأ', 'An-Naba'),
      100 => ('العاديات', 'Al-Adiyat'),
      114 => ('الناس', 'An-Nas'),
      _ => ('سورة رقم $id', 'Chapter $id'),
    }
];

/// Signed in with a Cairo timezone, two hours ahead of UTC in winter.
AuthState signedIn(String sessionId) => AuthState(
      status: AuthStatus.authenticated,
      sessionId: sessionId,
      user: BackendUser(
        termsVersion: currentTermsVersion,
        id: 'student-1',
        firebaseUid: 'firebase-1',
        preferredLanguage: 'ar',
        timezone: 'Africa/Cairo',
        createdAt: DateTime.utc(2026),
      ),
    );

class ProgressTestAuth extends StubAuthNotifier {
  ProgressTestAuth([AuthState? initialState])
      : super(initialState: initialState ?? signedIn('account-a'));

  int logoutCalls = 0;

  @override
  Future<void> logout() async => logoutCalls++;

  void switchTo(String sessionId) => state = signedIn(sessionId);
}

/// Pumps the production progress routes over a plain home page.
///
/// Without [settle], a request may still be pending when this returns.
Future<ProgressTestAuth> pumpProgress(
  WidgetTester tester,
  FakeProgressServer server, {
  String location = '/progress',
  bool rtl = true,
  Brightness brightness = Brightness.light,
  double textScale = 1,
  Size size = const Size(390, 844),
  bool settle = true,
  AuthState? initialAuth,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final auth = ProgressTestAuth(initialAuth);
  final router = GoRouter(routes: [
    GoRoute(
      path: '/',
      builder: (_, __) => const Scaffold(body: Text('origin page')),
    ),
    progressRoute('/progress'),
    GoRoute(
      path: '/circle',
      builder: (_, __) => const CircleProgressScreen(
          circleId: 'fajr', circleName: 'حلقة الفجر'),
    ),
    GoRoute(
      path: '/former',
      builder: (_, __) => const FormerCirclesScreen(),
    ),
  ]);
  addTearDown(router.dispose);
  final app = ProviderScope(
    overrides: [
      dioProvider.overrideWithValue(server.dio),
      authControllerProvider.overrideWith((_) => auth),
      progressCredentialsProvider.overrideWith((ref) => () async => (
            token: 'token',
            sessionId: ref.read(authControllerProvider).sessionId!,
          )),
    ],
    child: HalaqatyTestApp.router(
      brightness: brightness,
      routerConfig: router,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: Directionality(
          textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
          child: child!,
        ),
      ),
    ),
  );
  await tester.pumpWidget(app);
  unawaited(router.push(location));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }
  return auth;
}

/// Text as a reader sees it, without the invisible direction marks.
String withoutIsolates(String text) =>
    text.replaceAll(RegExp('[\u2060\u2066-\u2069]'), '');

/// Finds a text widget containing [text], ignoring direction marks.
Finder visibleText(String text) => find.byWidgetPredicate(
      (widget) =>
          widget is Text && withoutIsolates(widget.data ?? '').contains(text),
      description: 'text containing "$text"',
    );

final _contentScrollable = find
    .descendant(
      of: find.byKey(const Key('progressContent')),
      matching: find.byType(Scrollable),
    )
    .first;

double progressScrollExtent(WidgetTester tester) =>
    tester.state<ScrollableState>(_contentScrollable).position.maxScrollExtent;

double progressScrollOffset(WidgetTester tester) =>
    tester.state<ScrollableState>(_contentScrollable).position.pixels;

Future<void> scrollProgressTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(finder, 250,
      scrollable: _contentScrollable, maxScrolls: 120);
  await tester.pumpAndSettle();
}
