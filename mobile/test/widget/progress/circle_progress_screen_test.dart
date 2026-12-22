import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_load_controller.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';

import 'progress_test_app.dart';

const _summary = '/circles/fajr/progress';
const _insights = '/circles/fajr/surah-insights';
const _student = '/circles/fajr/progress/ahmad';

Finder _row(String id) => find.byKey(Key('circleStudent-$id'));
final _search = find.byKey(const Key('studentSearch'));
final _allCircles = find.byKey(const Key('progressScope-all'));

Future<void> _openTab(WidgetTester tester, String name) async {
  final tab = find.byKey(Key('progressTab-$name'));
  await tester.ensureVisible(tab);
  await tester.tap(tab);
  await tester.pumpAndSettle();
}

Future<void> _openStudent(WidgetTester tester) async {
  await tester.tap(_row('ahmad'));
  await tester.pumpAndSettle();
}

void main() {
  group('Circle progress', () {
    testWidgets('shows rates with counts, support, and former students',
        (tester) async {
      final server = FakeProgressServer()
        ..students = [
          studentJson('ahmad', 'أحمد محمد'),
          studentJson('yusuf', 'يوسف علي',
              attendance: (9, 9),
              practice: (0, 9),
              supportFlag: true,
              withoutRecitation: 8),
          studentJson('khaled', 'خالد إبراهيم',
              active: false,
              attendance: (0, 0),
              practice: (0, 0),
              lastPracticedAt: null),
        ]
        ..insights = [insightJson(2)];
      await pumpProgress(tester, server,
          location: '/circle', size: const Size(390, 1400));

      expect(visibleText('آخر 30 يومًا'), findsOneWidget);
      expect(visibleText('الحضور: 80% (4 من 5)'), findsOneWidget);
      expect(visibleText('التسميع: 75% (3 من 4)'), findsOneWidget);
      expect(visibleText('آخر تلاوة: 17 ديسمبر'), findsNWidgets(2));
      expect(visibleText('قد يحتاج إلى دعم'), findsOneWidget);
      expect(visibleText('حضر 8 جلسات دون تلاوة مكتملة.'), findsOneWidget);
      expect(visibleText('ليس عضوًا حاليًا'), findsOneWidget);
      expect(visibleText('الحضور: غير متاح (0 من 0)'), findsOneWidget);
      expect(visibleText('لا توجد تلاوات بعد'), findsOneWidget);
      expect(visibleText('البقرة'), findsOneWidget);
      expect(visibleText('تقييمات «يحتاج مراجعة» أو «إعادة»: 3، عدد الطلاب: 2'),
          findsOneWidget);
    });

    testWidgets("shows the server's support flag without computing one",
        (tester) async {
      final server = FakeProgressServer()
        ..students = [
          studentJson('ahmad', 'أحمد محمد',
              supportFlag: false, withoutRecitation: 20),
          studentJson('yusuf', 'يوسف علي',
              supportFlag: true, withoutRecitation: 1),
        ];
      await pumpProgress(tester, server, location: '/circle');

      final flag = visibleText('قد يحتاج إلى دعم');
      expect(
          find.descendant(of: _row('yusuf'), matching: flag), findsOneWidget);
      expect(flag, findsOneWidget);
    });

    testWidgets('searches names in any Arabic spelling', (tester) async {
      final server = FakeProgressServer()
        ..students = [
          studentJson('ahmad', 'أَحْمد محمد'),
          studentJson('rené', 'René Dupont'),
        ];
      await pumpProgress(tester, server, location: '/circle');

      await tester.enterText(_search, 'احمد م');
      await tester.pumpAndSettle();
      expect(_row('ahmad'), findsOneWidget);
      expect(_row('rené'), findsNothing);

      await tester.enterText(_search, 'xyz');
      await tester.pumpAndSettle();
      await tester.tap(find.text('مسح البحث'));
      await tester.pumpAndSettle();
      expect(_row('rené'), findsOneWidget);
    });

    testWidgets('the summary and the insights load and retry apart',
        (tester) async {
      var insightsFail = true;
      final server = FakeProgressServer()..insights = [insightJson(2)];
      server.onRequest =
          (request) => request.path == _insights && insightsFail ? 500 : null;
      await pumpProgress(tester, server, location: '/circle');
      expect(_row('ahmad'), findsOneWidget);

      insightsFail = false;
      await scrollProgressTo(tester, find.byKey(const Key('progressRetry')));
      await tester.tap(find.byKey(const Key('progressRetry')));
      await tester.pumpAndSettle();
      await scrollProgressTo(tester, visibleText('البقرة'));
      expect(server.requestsTo(_summary), hasLength(1));
    });

    testWidgets('explains an empty circle', (tester) async {
      await pumpProgress(tester, FakeProgressServer()..students = [],
          location: '/circle', rtl: false);

      expect(find.text('No students yet'), findsOneWidget);
    });

    testWidgets('switching account clears the students and the search',
        (tester) async {
      final server = FakeProgressServer();
      final auth = await pumpProgress(tester, server, location: '/circle');
      await tester.enterText(_search, 'أحمد');
      await tester.pumpAndSettle();

      final nextAccount = Completer<Object?>();
      server.onRequest = (_) => nextAccount.future;
      auth.switchTo('account-b');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(visibleText('أحمد'), findsNothing);

      nextAccount.complete(500);
      await tester.pumpAndSettle();
      server.onRequest = null;
      await tester.tap(find.byKey(const Key('progressRetry')).first);
      await tester.pumpAndSettle();
      expect(_row('ahmad'), findsOneWidget);
      expect(find.text('أحمد'), findsNothing, reason: 'the search is empty');
    });

    testWidgets('denied access reveals nothing and offers Back',
        (tester) async {
      final server = FakeProgressServer()..insights = [insightJson(2)];
      server.onRequest = (request) => request.path == _summary ? 403 : null;
      await pumpProgress(tester, server, location: '/circle');

      expect(find.byKey(const Key('progressLeave')), findsOneWidget);
      expect(visibleText('البقرة'), findsNothing);
    });
  });

  group('Student progress', () {
    testWidgets('a teacher switches the map and recitations to all circles',
        (tester) async {
      final server = FakeProgressServer()
        ..canAssess = true
        ..sessions = [
          sessionJson('s1', recitations: [recitationJson('r1')]),
          sessionJson('s2'),
        ];
      await pumpProgress(tester, server, location: '/circle');
      await _openStudent(tester);

      expect(visibleText('أحمد محمد، حلقة الفجر'), findsOneWidget);
      expect(_allCircles, findsNothing);
      await _openTab(tester, 'map');
      await tester.tap(_allCircles);
      await tester.pumpAndSettle();
      expect(
          server.requestsTo(_student).last.queryParameters, {'scope': 'all'});

      await _openTab(tester, 'recitations');
      expect(find.byKey(const Key('recitation-r1')), findsOneWidget);
      expect(server.requestsTo('$_student/sessions').last.queryParameters,
          {'scope': 'all'});

      final before = server.requests.length;
      for (final tab in ['attendance', 'statistics']) {
        await _openTab(tester, tab);
        expect(_allCircles, findsNothing);
      }
      final own = server.requests.skip(before);
      expect(own.map((request) => request.path), contains('$_student/stats'));
      expect(own.where((request) => request.queryParameters['scope'] == 'all'),
          isEmpty,
          reason: 'attendance never leaves its circle');
    });

    testWidgets('a supervisor sees the circle only and cannot assess',
        (tester) async {
      await pumpProgress(tester, FakeProgressServer(), location: '/circle');
      await _openStudent(tester);

      for (final tab in ['attendance', 'map', 'recitations', 'statistics']) {
        await _openTab(tester, tab);
        expect(_allCircles, findsNothing);
        expect(visibleText('حلقة الفجر فقط'), findsOneWidget);
      }
      await _openTab(tester, 'map');
      expect(visibleText('لتقييم حفظها'), findsNothing);
      await tester.tap(find.byKey(const Key('surahTile-2')));
      await tester.pumpAndSettle();
      expect(find.text('تفاصيل السورة'), findsOneWidget);
      expect(find.byKey(const Key('assessmentCard')), findsNothing);
    });

    testWidgets("opens a recitation from the list's own data", (tester) async {
      final server = FakeProgressServer()
        ..sessions = [
          sessionJson('s1', recitations: [
            recitationJson('r1', notes: 'انتبه لأحكام المد.'),
          ]),
        ];
      await pumpProgress(tester, server, location: '/circle');
      await _openStudent(tester);
      await _openTab(tester, 'recitations');
      final before = server.requests.length;

      await tester.tap(find.byKey(const Key('recitation-r1')));
      await tester.pumpAndSettle();

      expect(find.text('تفاصيل التلاوة'), findsOneWidget);
      expect(visibleText('انتبه لأحكام المد.'), findsOneWidget);
      expect(server.requests, hasLength(before));
      await tester.tap(find.text('عرض السورة'));
      await tester.pumpAndSettle();
      expect(server.requests.last.path, '$_student/surahs/67');
    });

    testWidgets('a late answer for another scope or student never appears',
        (tester) async {
      final late = Completer<Object?>();
      final server = FakeProgressServer()
        ..canAssess = true
        ..students = [
          studentJson('ahmad', 'أحمد محمد'),
          studentJson('yusuf', 'يوسف علي'),
        ];
      server.onRequest = (request) => switch (request.path) {
            _student when request.queryParameters['scope'] == 'all' =>
              late.future,
            '/circles/fajr/progress/yusuf/sessions' => pageJson([]),
            '/circles/fajr/progress/yusuf' => mapJson({}),
            _ => null,
          };
      await pumpProgress(tester, server, location: '/circle');
      await _openStudent(tester);
      await _openTab(tester, 'map');
      await tester.tap(_allCircles);
      await tester.pump();
      await tester.tap(find.byKey(const Key('progressScope-circle')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('progressBack')));
      await tester.pumpAndSettle();
      await tester.tap(_row('yusuf'));
      await tester.pumpAndSettle();
      await _openTab(tester, 'map');
      expect(visibleText('يوسف علي'), findsOneWidget);
      late.complete(mapJson({1: surahJson(1, status: 'memorized')}));
      await tester.pumpAndSettle();

      expect(visibleText('محفوظة'), findsNothing);
    });

    testWidgets('losing the teacher role returns to this circle',
        (tester) async {
      final server = FakeProgressServer()
        ..canAssess = true
        ..surahs = {1: surahJson(1, status: 'in_progress')};
      await pumpProgress(tester, server, location: '/circle');
      await _openStudent(tester);
      await _openTab(tester, 'map');

      server
        ..canAssess = false
        ..onRequest =
            (request) => request.queryParameters['scope'] == 'all' ? 403 : null;
      await tester.tap(_allCircles);
      await tester.pumpAndSettle();

      expect(_allCircles, findsNothing);
      expect(visibleText('حلقة الفجر فقط'), findsOneWidget);
      expect(visibleText('قيد الحفظ'), findsOneWidget);
    });

    testWidgets('Statistics alone shows that staff access ended',
        (tester) async {
      final server = FakeProgressServer()..canAssess = true;
      await pumpProgress(tester, server, location: '/circle');
      await _openStudent(tester);
      server
        ..canAssess = false
        ..accessUntil = '2026-12-01T15:00:00Z'
        ..lastDay = '2026-12-01';
      await _openTab(tester, 'statistics');

      const readOnly = 'للقراءة فقط، السجلات حتى 1 ديسمبر 2026';
      expect(visibleText(readOnly), findsOneWidget);
      expect(find.text('آخر أسبوع كامل'), findsNWidgets(2));
      await tester.tap(find.byKey(const Key('progressBack')));
      await tester.pumpAndSettle();
      expect(visibleText(readOnly), findsOneWidget);
      expect(visibleText('آخر 30 يومًا من وصولك'), findsOneWidget);
    });

    testWidgets('an erased student’s page is gone and reveals nothing',
        (tester) async {
      final server = FakeProgressServer()..sessions = [sessionJson('s1')];
      await pumpProgress(tester, server, location: '/circle');
      // The student was erased after the list was read (FR-056).
      server.onRequest =
          (request) => request.path.contains('/progress/ahmad') ? 404 : null;
      await _openStudent(tester);

      expect(find.byKey(const Key('progressLeave')), findsOneWidget);
      expect(visibleText('أحمد'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('losing access clears every open screen of the student',
        (tester) async {
      var hasAccess = true;
      final server = FakeProgressServer()
        ..sessions = [sessionJson('s1')]
        ..surahs = {1: surahJson(1, status: 'memorized')};
      server.onRequest = (request) => hasAccess ? null : 403;
      await pumpProgress(tester, server, location: '/circle');
      await _openStudent(tester);
      await _openTab(tester, 'map');
      hasAccess = false;
      await tester.tap(find.byKey(const Key('surahTile-1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('progressLeave')), findsOneWidget);
      expect(visibleText('أحمد'), findsNothing);
      // The screens below are hidden, so look at the data they still hold.
      final held = ProviderScope.containerOf(
              tester.element(find.byKey(const Key('progressLeave'))))
          .read(sessionsProvider((
        scope: (studentId: 'ahmad', circleId: 'fajr', allCircles: false),
        practicedOnly: false,
      )));
      expect(held.pages, isEmpty);
      expect(held.failure, ProgressFailure.unavailable,
          reason: 'dropped, not loading again');

      await tester.tap(find.byKey(const Key('progressBack')));
      await tester.pumpAndSettle();
      expect(visibleText('محفوظة'), findsNothing);
      expect(visibleText('أحمد'), findsNothing);

      await tester.tap(find.byKey(const Key('progressBack')));
      await tester.pumpAndSettle();
      expect(_row('ahmad'), findsNothing);
    });
  });

  for (final rtl in [true, false]) {
    testWidgets('staff screens fit a small phone at 200% text (rtl: $rtl)',
        (tester) async {
      final server = FakeProgressServer()
        ..canAssess = true
        ..students = [
          studentJson('ahmad', 'أحمد محمد عبد الرحمن الأنصاري',
              supportFlag: true, withoutRecitation: 12),
        ]
        ..insights = [insightJson(2)]
        ..sessions = [
          sessionJson('s1', recitations: [recitationJson('r1')]),
        ];
      await pumpProgress(tester, server,
          location: '/circle',
          rtl: rtl,
          textScale: 2,
          size: const Size(320, 640));
      await scrollProgressTo(tester, _row('ahmad'));
      await _openStudent(tester);
      for (final tab in ['map', 'recitations', 'statistics']) {
        await _openTab(tester, tab);
        expect(tester.takeException(), isNull);
      }
    });
  }
}
