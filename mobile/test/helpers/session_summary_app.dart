import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/quran/quran_surahs.dart';
import 'package:halaqaty_mobile/features/attendance/application/attendance_controller.dart';
import 'package:halaqaty_mobile/features/attendance/data/attendance_api_client.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/attendance_screen.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';
import 'package:halaqaty_mobile/features/progress/data/report_sharer.dart';

import '../widget/progress/progress_test_app.dart';
import 'halaqaty_test_app.dart';
import 'stub_auth_notifier.dart';

/// An ended session of circle `fajr` on 17 December 2026, as staff open it.
/// Layla recited twice, Omar once with the grade "Repeat". Maryam was late,
/// Yusuf absent, and Sara excused.
class SessionSummaryApp {
  List<Json> attendance = [
    attendanceJson('sara', 'سارة نبيل', 'excused', reason: 'سفر عائلي'),
    attendanceJson('yusuf', 'يوسف كمال', 'absent'),
    attendanceJson('omar', 'عمر سالم', 'present'),
    attendanceJson('layla', 'ليلى حسن', 'present'),
    attendanceJson('maryam', 'مريم عادل', 'late'),
  ];
  List<Json> turns = [
    turnJson('layla', 'ليلى حسن',
        recitationJson('r1', from: 1, to: 15, type: 'new_memorization')),
    turnJson('omar', 'عمر سالم',
        recitationJson('r2', surah: 78, to: 20, grade: 'repeat')),
    turnJson('layla', 'ليلى حسن',
        recitationJson('r3', surah: 68, to: 33, grade: null)),
  ];

  /// The open parts of the circle's current students.
  Map<String, List<Json>> assignments = {
    'layla': [partJson('new_memorization', rangeJson(67, 16, 30))],
    'omar': [],
    'maryam': [],
    'yusuf': [],
    'sara': [],
  };

  /// Statuses to fail with, by the last word of the path.
  final failures = <String, int>{};

  /// Answers that wait until completed, by the last word of the path.
  final holds = <String, Completer<void>>{};
  final requests = <RequestOptions>[];

  /// What reached the phone's share list.
  final shared = <Uint8List>[];
  bool canShare = true;

  static const circlePath = '/circles/fajr/sessions/session-1/recitations';

  Dio get _dio => Dio()
    ..interceptors.add(InterceptorsWrapper(onRequest: (options, handler) async {
      requests.add(options);
      final subject = options.path.split('/').last;
      await holds[subject]?.future;
      if (failures[subject] case final status?) {
        handler.reject(DioException.badResponse(
          statusCode: status,
          requestOptions: options,
          response: Response(requestOptions: options, statusCode: status),
        ));
        return;
      }
      final Object body = switch (options.path) {
        circlePath => {'data': turns},
        '/circles/fajr/assignments' => {
            'data': [
              for (final MapEntry(key: id, value: parts) in assignments.entries)
                {'student_id': id, 'parts': parts},
            ],
          },
        _ when options.method != 'GET' => attendance
            .singleWhere((record) => options.path.contains(record['user_id'])),
        _ => attendance,
      };
      handler.resolve(
          Response(requestOptions: options, statusCode: 200, data: body));
    }));

  Future<void> pump(
    WidgetTester tester, {
    bool rtl = true,
    bool isStaff = true,
    String? circleId = 'fajr',
    Brightness brightness = Brightness.light,
    double textScale = 1,
    Size? size = const Size(390, 844),
  }) async {
    if (size != null) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }
    final dio = _dio;
    await tester.pumpWidget(ProviderScope(
      key: UniqueKey(),
      overrides: [
        dioProvider.overrideWithValue(dio),
        authControllerProvider.overrideWith(
            (_) => StubAuthNotifier(initialState: signedInAs('teacher'))),
        progressCredentialsProvider.overrideWithValue(
            () async => (token: 'token', sessionId: 'backend-session')),
        reportSharerProvider.overrideWithValue(_FakeSharer(this)),
        attendanceControllerProvider.overrideWith((_, args) =>
            AttendanceController(
                AttendanceApiClient(dio),
                () async => (token: 'token', sessionId: 'backend-session'),
                args.sessionId,
                canCorrect: args.canCorrect)),
      ],
      child: HalaqatyTestApp(
        brightness: brightness,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: Directionality(
              textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
              child: child!),
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => AttendanceScreen(
                      sessionId: 'session-1',
                      canCorrect: isStaff,
                      circleId: circleId,
                      circleName: rtl ? 'حلقة الفجر' : 'Fajr Circle',
                      startedAt: DateTime.utc(2026, 12, 17, 17),
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ));
    await open(tester);
  }

  /// Opens the summary from the page below it.
  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }
}

class _FakeSharer implements ReportSharer {
  _FakeSharer(this._app);

  final SessionSummaryApp _app;

  @override
  Future<bool> share(Uint8List png) async {
    if (_app.canShare) _app.shared.add(png);
    return _app.canShare;
  }

  @override
  Future<void> clearAll() async {}

  @override
  void dispose() {}
}

Json attendanceJson(String? id, String? name, String status,
        {String? reason}) =>
    {
      'session_id': 'session-1',
      'user_id': id,
      'display_name': name,
      'status': status,
      'source': 'automatic',
      'first_presence_at': null,
      'correction_id': reason == null ? null : 'correction-1',
      'correction': reason == null
          ? null
          : {
              'actor_id': 'teacher',
              'at': '2026-12-17T19:00:00Z',
              'reason': reason,
              'previous_status': 'absent',
              'new_status': status,
            },
    };

/// [recitation] with the Surah's real name.
Json turnJson(String id, String name, Json recitation) {
  final surah = quranSurahs[(recitation['surah_id'] as int) - 1];
  return {
    'student_id': id,
    'student_name': name,
    'recitation': {
      ...recitation,
      'surah_name_arabic': surah.nameArabic,
      'surah_name_transliterated': surah.nameTransliterated,
    },
  };
}

/// Presses Share in the report. Drawing the picture needs real time.
Future<void> shareReport(WidgetTester tester) async {
  await tester.runAsync(() async {
    await tester.tap(find.byKey(const Key('reportShare')));
    await tester.pump();
    await Future<void>.delayed(const Duration(milliseconds: 500));
  });
  await tester.pumpAndSettle();
}

/// Scrolls the summary or the report until [finder] shows, then taps it.
Future<void> tapInPage(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(finder, 200,
        scrollable: find.byType(Scrollable).last);
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}
