import 'dart:async';
import 'dart:ui' show SemanticsRole, Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show Assertiveness, SemanticsData;
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';

import 'progress_test_app.dart';

const _history = '/students/me/sessions/history';
const _circles = '/students/me/circles/history';

Finder _tab(String name) => find.byKey(Key('progressTab-$name'));
Finder _session(String id) => find.byKey(Key('progressSession-$id'));
Finder _excuse(String id) => find.byKey(Key('excuseEntry-$id'));
Finder _tile(int surah) => find.byKey(Key('surahTile-$surah'));
final _circleFilter = find.byKey(const Key('progressCircleFilter'));
final _search = find.byKey(const Key('surahSearch'));

Future<void> _openTab(WidgetTester tester, String name) async {
  await tester.tap(_tab(name));
  await tester.pumpAndSettle();
}

Future<void> _chooseCircle(WidgetTester tester, String label) async {
  await tester.tap(_circleFilter);
  await tester.pumpAndSettle();
  await tester.tap(visibleText(label).last);
  await tester.pumpAndSettle();
}

Finder _excuseChip(String id, String text) =>
    find.descendant(of: _excuse(id), matching: find.text(text));

final _retry = find.byKey(const Key('progressRefresh'));

Future<void> _retryExcuses(WidgetTester tester) async {
  await tester.tap(_retry);
  await tester.pumpAndSettle();
}

int _excuseCalls(FakeProgressServer server) => server.requests
    .where((request) => request.path.contains('excuse-requests'))
    .length;

/// Opens the excuse of session `s1`, sends [reason] if any, and goes back
/// without a connection.
Future<void> _leaveExcuseOffline(WidgetTester tester, FakeProgressServer server,
    {String? reason}) async {
  await tester.tap(_excuse('s1'));
  await tester.pumpAndSettle();
  if (reason != null) {
    await tester.enterText(find.byKey(const Key('excuseReason')), reason);
    await tester.pump();
    await tester.tap(find.byKey(const Key('excuseSend')));
    await tester.pumpAndSettle();
  }
  server.onRequest = (_) => throw Exception('offline');
  await tester.tap(find.byKey(const Key('progressBack')));
  await tester.pumpAndSettle();
}

String _elapsed(Duration duration) =>
    DateTime.now().toUtc().subtract(duration).toIso8601String();

void main() {
  group('My Progress attendance', () {
    testWidgets('shows status, recitation and unrecorded sessions in Arabic',
        (tester) async {
      final server = FakeProgressServer()
        ..sessions = [
          sessionJson('s1',
              status: 'late', recitations: [recitationJson('r1')]),
          sessionJson('s2', status: 'excused'),
          sessionJson('s3', status: null, startedAt: '2024-12-31T22:30:00Z'),
        ];
      await pumpProgress(tester, server);

      expect(visibleText('متأخر'), findsOneWidget);
      expect(visibleText('الملك 1–30، تلاوة مكتملة'), findsOneWidget);
      expect(visibleText('بعذر'), findsOneWidget);
      expect(visibleText('دون تلاوة مكتملة'), findsNWidgets(2));
      expect(visibleText('غير مسجل'), findsOneWidget);
      expect(visibleText('لا تدخل في نسب الحضور'), findsOneWidget);
      expect(visibleText('1 يناير 2025'), findsOneWidget,
          reason: '22:30 UTC on 31 December is already January in Cairo');
      expect(visibleText('·'), findsNothing,
          reason: 'a middle dot reads as an Arabic zero');
    });

    testWidgets('offers an excuse for a missed session only', (tester) async {
      final server = FakeProgressServer()
        ..sessions = [
          for (final status in ['absent', 'excused', 'present', 'late', null])
            sessionJson('$status', status: status),
          {...sessionJson('left', status: 'absent'), 'circle_id': 'rahma'},
        ];
      await pumpProgress(tester, server, size: const Size(390, 1600));
      for (final (id, isOffered) in [
        ('absent', true),
        ('excused', true),
        ('present', false),
        ('late', false),
        ('null', false),
        ('left', false),
      ]) {
        expect(_excuse(id), isOffered ? findsOneWidget : findsNothing,
            reason: id);
      }
      expect(
          server.requests
              .where((request) => request.path.contains('excuse-requests')),
          hasLength(2),
          reason: 'a circle without requests costs one look-up');
    });

    testWidgets('an existing request shows its status, even when they attended',
        (tester) async {
      final server = FakeProgressServer()
        ..sessions = [
          sessionJson('s1', status: 'late'),
          sessionJson('s2', status: 'absent'),
        ];
      server.excuses.requests.add(
          excuseJson('r1', status: 'approved', target: {'session_id': 's1'}));
      await pumpProgress(tester, server);
      expect(
          find.descendant(of: _excuse('s1'), matching: find.text('عذر مقبول')),
          findsOneWidget);
      expect(find.descendant(of: _excuse('s2'), matching: find.text('اعتذار')),
          findsOneWidget);

      await tester.tap(_excuse('s1'));
      await tester.pumpAndSettle();
      expect(find.text('عندي امتحان في المدرسة.'), findsOneWidget);
    });

    testWidgets(
        'after an offline start, a request shows once the user is known',
        (tester) async {
      final server = FakeProgressServer()
        ..sessions = [sessionJson('s1', status: 'absent')];
      server.excuses.requests.add(
          excuseJson('r1', status: 'approved', target: {'session_id': 's1'}));
      final auth = await pumpProgress(tester, server,
          initialAuth: const AuthState(
              status: AuthStatus.authenticated, sessionId: 'account-a'));
      expect(find.text('عذر مقبول'), findsNothing);

      auth.learnUser(signedIn('account-a').user!);
      // Two look-ups in a row, with nothing on screen moving in between.
      await tester.pumpAndSettle();
      await tester.pumpAndSettle();
      expect(find.text('عذر مقبول'), findsOneWidget);

      await tester.tap(_excuse('s1'));
      await tester.pumpAndSettle();
      expect(find.text('عندي امتحان في المدرسة.'), findsOneWidget);
    });

    testWidgets('an excuse sent from a row replaces its action with a status',
        (tester) async {
      final server = FakeProgressServer()
        ..sessions = [sessionJson('s1', status: 'absent')];
      await pumpProgress(tester, server);
      await tester.tap(_excuse('s1'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('excuseReason')), 'مرض');
      await tester.pump();
      await tester.tap(find.byKey(const Key('excuseSend')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('progressBack')));
      await tester.pumpAndSettle();
      expect(
          find.descendant(
              of: _excuse('s1'), matching: find.text('عذر قيد المراجعة')),
          findsOneWidget);
    });

    testWidgets('the excuse is a separate 48dp button that adds no row',
        (tester) async {
      final semantics = tester.ensureSemantics();
      final server = FakeProgressServer()
        ..sessions = [
          sessionJson('s1', status: 'absent'),
          sessionJson('s2', status: 'present'),
        ];
      await pumpProgress(tester, server);
      expect(tester.getSize(_excuse('s1')).height, 48);
      expect(tester.getSize(_excuse('s1')).width, greaterThanOrEqualTo(48));
      expect(
          tester.getSize(_session('s1')).height -
              tester.getSize(_session('s2')).height,
          lessThan(48),
          reason: 'at most a wrapped line, never a row for the button');
      expect(tester.getSemantics(_excuse('s1')),
          isSemantics(label: 'اعتذار', isButton: true, hasTapAction: true));
      expect(tester.getSemantics(_excuse('s1')).hint,
          allOf(contains('حلقة الفجر'), contains('17 ديسمبر')));
      expect(tester.getSemantics(_session('s1')).label, contains('غائب'));
      expect(
          tester.getSemantics(_session('s1')).label, isNot(contains('اعتذار')));
      semantics.dispose();
    });

    for (final (status, isApplicable, arabic, english) in [
      ('pending', true, 'عذر قيد المراجعة', 'Excuse under review'),
      ('approved', true, 'عذر مقبول', 'Excuse accepted'),
      ('rejected', true, 'عذر غير مقبول', 'Excuse not accepted'),
      ('rejected', false, 'عذر مغلق', 'Excuse closed'),
    ]) {
      for (final rtl in [true, false]) {
        testWidgets(
            'beside the attendance, "$english" names the excuse, rtl: $rtl',
            (tester) async {
          final server = FakeProgressServer()
            ..sessions = [sessionJson('s1', status: 'absent')];
          server.excuses.requests.add(excuseJson('r1',
              status: status,
              isApplicable: isApplicable,
              target: {'session_id': 's1'}));
          await pumpProgress(tester, server, rtl: rtl);
          expect(_excuseChip('s1', rtl ? arabic : english), findsOneWidget);
        });
      }
    }

    testWidgets('an excuse goes below the date where both would not fit',
        (tester) async {
      final server = FakeProgressServer()
        ..sessions = [sessionJson('s1', status: 'absent')];
      server.excuses.requests.add(
          excuseJson('r1', status: 'rejected', target: {'session_id': 's1'}));
      await pumpProgress(tester, server,
          rtl: false, textScale: 1.3, size: const Size(320, 800));
      expect(
          tester.getTopLeft(_excuse('s1')).dy,
          greaterThan(
              tester.getBottomLeft(visibleText('No completed recitation')).dy));
    });

    testWidgets('looks up each session once while the screen is open',
        (tester) async {
      final server = FakeProgressServer()
        ..sessions = [
          for (var i = 0; i < 40; i++) sessionJson('s$i', status: 'absent'),
        ];
      server.excuses.requests
          .add(excuseJson('r1', target: {'session_id': 's0'}));
      await pumpProgress(tester, server, size: const Size(390, 8000));
      expect(_excuseCalls(server), 41, reason: 'one for the circle first');

      await _openTab(tester, 'map');
      await _openTab(tester, 'attendance');
      expect(_excuseCalls(server), 41);
      expect(_excuseChip('s0', 'عذر قيد المراجعة'), findsOneWidget);
    });

    testWidgets('offers nothing before the look-up ends', (tester) async {
      final answer = Completer<Object?>();
      final server = FakeProgressServer()
        ..sessions = [sessionJson('s1', status: 'absent')]
        ..onRequest = (request) =>
            request.path.contains('excuse-requests') ? answer.future : null;
      await pumpProgress(tester, server);
      expect(_session('s1'), findsOneWidget);
      expect(_excuse('s1'), findsNothing);
      answer.complete(pageJson([]));
      await tester.pumpAndSettle();
      expect(_excuse('s1'), findsOneWidget);
    });

    testWidgets('offers no excuse until an active membership is loaded',
        (tester) async {
      final answer = Completer<Object?>();
      final server = FakeProgressServer()
        ..sessions = [sessionJson('s1', status: 'absent')]
        ..onRequest =
            (request) => request.path == _circles ? answer.future : null;
      await pumpProgress(tester, server, settle: false);
      await tester.pump(const Duration(seconds: 1));
      expect(_excuseCalls(server), 1);
      expect(_excuse('s1'), findsNothing);
      answer.complete(pageJson([circleJson('fajr', 'حلقة الفجر')]));
      await tester.pumpAndSettle();
      expect(_excuse('s1'), findsOneWidget);
    });

    for (final (name, failure) in [
      ('offline', Exception('offline')),
      ('429', 429),
      ('500', 500),
    ]) {
      testWidgets('after $name offers nothing until a retry finds the request',
          (tester) async {
        final server = FakeProgressServer()
          ..sessions = [sessionJson('s1', status: 'absent')]
          ..onRequest = (request) => !request.path.contains('excuse-requests')
              ? null
              : failure is Exception
                  ? throw failure
                  : failure;
        server.excuses.requests
            .add(excuseJson('r1', target: {'session_id': 's1'}));
        await pumpProgress(tester, server);
        expect(_excuse('s1'), findsNothing);
        expect(find.text('تعذر تحميل بعض الأعذار.'), findsOneWidget);

        server.onRequest = null;
        await _retryExcuses(tester);
        expect(_excuseChip('s1', 'عذر قيد المراجعة'), findsOneWidget);
        expect(_retry, findsNothing);
      });
    }

    testWidgets('after 429, sends one request per Retry until one succeeds',
        (tester) async {
      final server = FakeProgressServer()
        ..sessions = [
          for (var i = 0; i < 40; i++) sessionJson('s$i', status: 'absent'),
        ]
        ..onRequest =
            (request) => request.path.contains('excuse-requests') ? 429 : null;
      await pumpProgress(tester, server);
      expect(_excuseCalls(server), 1);

      await scrollProgressTo(tester, _session('s30'));
      await _openTab(tester, 'map');
      await _openTab(tester, 'attendance');
      expect(_excuseCalls(server), 1, reason: 'new rows wait as well');

      await _retryExcuses(tester);
      expect(_excuseCalls(server), 2);

      server.onRequest = null;
      await _retryExcuses(tester);
      expect(_excuse('s0'), findsOneWidget);
      expect(_retry, findsNothing);
    });

    testWidgets('a circle the student cannot read asks for no retry',
        (tester) async {
      final server = FakeProgressServer()
        ..sessions = [sessionJson('s1', status: 'absent')]
        ..onRequest =
            (request) => request.path.contains('excuse-requests') ? 403 : null;
      await pumpProgress(tester, server);
      expect(_excuse('s1'), findsNothing);
      expect(_retry, findsNothing);
    });

    testWidgets('a failed refresh keeps a known status', (tester) async {
      final server = FakeProgressServer()
        ..sessions = [sessionJson('s1', status: 'absent')];
      server.excuses.requests
          .add(excuseJson('r1', target: {'session_id': 's1'}));
      await pumpProgress(tester, server);
      await _leaveExcuseOffline(tester, server);
      expect(_excuseChip('s1', 'عذر قيد المراجعة'), findsOneWidget);
      expect(_retry, findsOneWidget);
    });

    testWidgets('a failed refresh after sending does not offer it again',
        (tester) async {
      final server = FakeProgressServer()
        ..sessions = [sessionJson('s1', status: 'absent')];
      await pumpProgress(tester, server);
      await _leaveExcuseOffline(tester, server, reason: 'مرض');
      expect(_excuse('s1'), findsNothing);

      server.onRequest = null;
      await _retryExcuses(tester);
      expect(_excuseChip('s1', 'عذر قيد المراجعة'), findsOneWidget);
    });

    testWidgets('switching account discards the excuses in the list',
        (tester) async {
      final server = FakeProgressServer()
        ..sessions = [sessionJson('s1', status: 'absent')];
      server.excuses.requests
          .add(excuseJson('r1', target: {'session_id': 's1'}));
      final auth = await pumpProgress(tester, server);
      expect(_excuseChip('s1', 'عذر قيد المراجعة'), findsOneWidget);
      server.excuses.requests.clear();
      auth.switchTo('account-b');
      await _settleAfterLoading(tester);
      expect(_excuseChip('s1', 'اعتذار'), findsOneWidget);
    });

    testWidgets('switching account discards an open excuse and typed text',
        (tester) async {
      final server = FakeProgressServer()
        ..sessions = [sessionJson('s1', status: 'absent')];
      server.excuses.requests
          .add(excuseJson('r1', target: {'session_id': 's1'}));
      final auth = await pumpProgress(tester, server);
      await tester.tap(_excuse('s1'));
      await tester.pumpAndSettle();
      expect(find.text('عندي امتحان في المدرسة.'), findsOneWidget);

      server.excuses.requests.clear();
      auth.switchTo('account-b');
      await _settleAfterLoading(tester);
      expect(find.text('عندي امتحان في المدرسة.'), findsNothing);

      await tester.enterText(find.byKey(const Key('excuseReason')), 'سر');
      await tester.pumpAndSettle();
      auth.switchTo('account-c');
      await _settleAfterLoading(tester);
      expect(find.byKey(const Key('excuseReason')), findsOneWidget);
      expect(find.text('سر'), findsNothing);
      expect(find.text('0 / 500'), findsOneWidget);
    });

    testWidgets('an unknown status is neutral and leaves other rows alone',
        (tester) async {
      final server = FakeProgressServer()
        ..sessions = [
          sessionJson('new', status: 'attended_remotely'),
          sessionJson('known'),
        ];
      await pumpProgress(tester, server);

      expect(visibleText('حالة غير معروفة'), findsOneWidget);
      expect(visibleText('حاضر'), findsOneWidget);
      expect(visibleText('لا تدخل في نسب الحضور'), findsNothing,
          reason: 'the session does have a record');
    });

    testWidgets('a new student sees why the list is empty', (tester) async {
      await pumpProgress(tester, FakeProgressServer());

      expect(find.text('لا توجد جلسات بعد'), findsOneWidget);
    });
  });

  testWidgets('each section says once, politely, that it has loaded',
      (tester) async {
    final semantics = tester.ensureSemantics();
    final server = FakeProgressServer();
    server.onRequest = (request) {
      if (request.path != _history) return null;
      final isFirst = request.queryParameters['cursor'] == null;
      return pageJson([sessionJson(isFirst ? 's1' : 's2')],
          next: isFirst ? 'page-2' : null);
    };
    await pumpProgress(tester, server);

    void expectAnnouncedOnce() {
      final announcement = tester.takeAnnouncements().single;
      expect(announcement.message, 'اكتمل التحميل');
      expect(announcement.assertiveness, Assertiveness.polite);
    }

    expectAnnouncedOnce();
    await _openTab(tester, 'map');
    expectAnnouncedOnce();
    await _openTab(tester, 'attendance');
    expect(tester.takeAnnouncements(), isEmpty,
        reason: 'the tab was already loaded');
    semantics.dispose();
  });

  testWidgets('returning from a loading tab to a loaded one says nothing',
      (tester) async {
    final semantics = tester.ensureSemantics();
    final pending = Completer<Object?>();
    final server = FakeProgressServer();
    server.onRequest = (request) =>
        request.queryParameters['practiced_only'] == true
            ? pending.future
            : null;
    await pumpProgress(tester, server);
    tester.takeAnnouncements();

    await tester.tap(_tab('recitations'));
    await tester.pump();
    await tester.tap(_tab('attendance'));
    await tester.pump();

    expect(tester.takeAnnouncements(), isEmpty);
    pending.complete(pageJson([]));
    await tester.pumpAndSettle();
    semantics.dispose();
  });

  group('My Progress tabs', () {
    testWidgets('offers four tabs and announces the selected one',
        (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpProgress(tester, FakeProgressServer(), rtl: false);

      SemanticsData tab(String name) =>
          tester.getSemantics(_tab(name)).getSemanticsData();
      expect(tab('attendance').flagsCollection.isSelected, Tristate.isTrue);
      expect(tab('map').flagsCollection.isSelected, Tristate.isFalse);
      expect(tab('map').role, SemanticsRole.tab);
      expect(tab('map').label, 'Quran map');
      expect(tab('statistics').label, 'Statistics');

      await _openTab(tester, 'map');
      expect(tab('map').flagsCollection.isSelected, Tristate.isTrue);
      semantics.dispose();
    });

    testWidgets('a visited tab keeps its data and starts at the top',
        (tester) async {
      final server = FakeProgressServer()
        ..sessions = [for (var i = 0; i < 20; i++) sessionJson('s$i')];
      await pumpProgress(tester, server);
      await scrollProgressTo(tester, _session('s12'));
      expect(progressScrollOffset(tester), greaterThan(0));

      await _openTab(tester, 'map');
      expect(progressScrollOffset(tester), 0);
      await _openTab(tester, 'attendance');

      expect(_session('s0'), findsOneWidget);
      expect(server.requestsTo(_history), hasLength(1));
    });
  });

  group('My Progress circle filter', () {
    testWidgets('lists circles from every page and marks those left',
        (tester) async {
      final server = FakeProgressServer();
      server.onRequest = (request) {
        if (request.path != _circles) return null;
        return request.queryParameters['cursor'] == null
            ? pageJson([circleJson('fajr', 'حلقة الفجر')], next: 'page-2')
            : pageJson([circleJson('huda', 'حلقة الهدى', active: false)]);
      };
      await pumpProgress(tester, server);
      await tester.tap(_circleFilter);
      await tester.pumpAndSettle();

      expect(visibleText('كل الحلقات'), findsWidgets);
      expect(visibleText('حلقة الفجر'), findsWidgets);
      expect(visibleText('حلقة الهدى (غادرتها)'), findsWidgets);
    });

    testWidgets('applies to every tab', (tester) async {
      final server = FakeProgressServer();
      await pumpProgress(tester, server);
      await _chooseCircle(tester, 'حلقة الفجر');
      await _openTab(tester, 'map');
      await _openTab(tester, 'recitations');

      expect(server.requestsTo('/students/me/progress').last.queryParameters,
          {'circle_id': 'fajr'});
      expect(
          server.requestsTo(_history).last.queryParameters,
          allOf(containsPair('circle_id', 'fajr'),
              containsPair('practiced_only', true)));
    });

    testWidgets('a slow answer for the previous circle never appears',
        (tester) async {
      final slowFajr = Completer<Object?>();
      final server = FakeProgressServer();
      server.onRequest = (request) {
        if (request.path != _history) return null;
        return switch (request.queryParameters['circle_id']) {
          'fajr' => slowFajr.future,
          'rahma' => pageJson([sessionJson('rahma')]),
          _ => null,
        };
      };
      await pumpProgress(tester, server);
      await tester.tap(_circleFilter);
      await tester.pumpAndSettle();
      await tester.tap(visibleText('حلقة الفجر').last);
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(_circleFilter);
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(visibleText('حلقة الرحمة').last);
      await tester.pumpAndSettle();
      slowFajr.complete(pageJson([sessionJson('fajr')]));
      await tester.pumpAndSettle();

      expect(_session('rahma'), findsOneWidget);
      expect(_session('fajr'), findsNothing);
    });

    testWidgets('a failed circle list can be retried beside working tabs',
        (tester) async {
      var online = false;
      final server = FakeProgressServer()..sessions = [sessionJson('s1')];
      server.onRequest =
          (request) => request.path == _circles && !online ? 500 : null;
      await pumpProgress(tester, server);
      expect(_session('s1'), findsOneWidget);

      online = true;
      await tester.tap(find.byKey(const Key('progressCirclesRetry')));
      await tester.pumpAndSettle();

      expect(_circleFilter, findsOneWidget);
      expect(find.byKey(const Key('progressCirclesRetry')), findsNothing);
    });
  });

  group('My Progress Quran map', () {
    testWidgets('shows the server status and coverage of each Surah',
        (tester) async {
      final server = FakeProgressServer()
        ..surahs = {
          // Nearly complete and barely started must not read 100% and 0%.
          1: surahJson(1, status: 'in_progress', covered: 285, percent: 99.65),
          2: surahJson(2,
              status: 'memorized',
              covered: 100,
              percent: 34.97,
              stale: true,
              revisedAt: _elapsed(const Duration(days: 34, hours: 1))),
          3: surahJson(3, status: 'needs_recap', covered: 1, percent: 0.35),
          4: surahJson(4, status: 'in_revision', covered: 286, percent: 100),
          5: surahJson(5, covered: 5, percent: 4.2),
          6: surahJson(6,
              status: 'memorized',
              covered: 1,
              percent: 1,
              // Over 30 days by this clock, but the server decides.
              revisedAt: _elapsed(const Duration(days: 40))),
        };
      await pumpProgress(tester, server);
      await _openTab(tester, 'map');

      expect(visibleText('قيد الحفظ، 99%'), findsOneWidget);
      expect(visibleText('محفوظة، 35%'), findsOneWidget);
      expect(visibleText('تحتاج مراجعة، 1%'), findsOneWidget);
      expect(visibleText('قيد المراجعة، 100%'), findsOneWidget);
      expect(visibleText('لم تبدأ، 4%، اختبار فقط'), findsOneWidget);
      expect(visibleText('آخر مراجعة منذ 34 يومًا'), findsOneWidget);
      expect(visibleText('آخر مراجعة'), findsOneWidget,
          reason: 'only a Surah the server calls stale carries the reminder');
    });

    testWidgets('a Surah approved without a recitation says approved',
        (tester) async {
      final server = FakeProgressServer()
        ..surahs = {
          2: surahJson(2,
              status: 'memorized',
              stale: true,
              revisionSource: 'assessment',
              revisedAt: _elapsed(const Duration(days: 30, hours: 1))),
        };
      await pumpProgress(tester, server, rtl: false);
      await _openTab(tester, 'map');

      expect(visibleText('Approved 30 days ago'), findsOneWidget);
    });

    testWidgets('an unknown status is neutral and leaves other tiles alone',
        (tester) async {
      final server = FakeProgressServer()
        ..surahs = {
          1: surahJson(1, status: 'mastered', covered: 7, ayahs: 7),
          2: surahJson(2, status: 'in_progress', covered: 143),
        };
      await pumpProgress(tester, server);
      await _openTab(tester, 'map');

      expect(visibleText('حالة غير معروفة، 100%'), findsOneWidget);
      expect(visibleText('قيد الحفظ، 50%'), findsOneWidget);
    });

    testWidgets('the search survives a circle change', (tester) async {
      await pumpProgress(tester, FakeProgressServer());
      await _openTab(tester, 'map');
      await tester.enterText(_search, 'البقرة');
      await tester.pumpAndSettle();
      await _chooseCircle(tester, 'حلقة الفجر');

      expect(tester.widget<TextField>(_search).controller!.text, 'البقرة');
      expect(_tile(2), findsOneWidget);
      expect(_tile(1), findsNothing);
    });

    testWidgets('builds tiles lazily and reaches the last Surah',
        (tester) async {
      await pumpProgress(tester, FakeProgressServer());
      await _openTab(tester, 'map');

      expect(_tile(1), findsOneWidget);
      expect(_tile(114), findsNothing);
      await scrollProgressTo(tester, _tile(114));
      expect(_tile(114), findsOneWidget);
    });

    testWidgets('search narrows the map and can be cleared', (tester) async {
      await pumpProgress(tester, FakeProgressServer());
      await _openTab(tester, 'map');

      await tester.enterText(_search, 'البقره');
      await tester.pumpAndSettle();
      expect(_tile(2), findsOneWidget);
      expect(_tile(1), findsNothing);

      await tester.enterText(_search, 'xyz');
      await tester.pumpAndSettle();
      await tester.tap(find.text('مسح البحث'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(_search).controller!.text, isEmpty);
      expect(_tile(1), findsOneWidget);
    });

    testWidgets('Back from a Surah restores circle, search and scroll',
        (tester) async {
      final server = FakeProgressServer();
      await pumpProgress(tester, server);
      await _chooseCircle(tester, 'حلقة الفجر');
      await _openTab(tester, 'map');
      await tester.enterText(_search, '1');
      await tester.pumpAndSettle();
      await scrollProgressTo(tester, _tile(114));
      final offset = progressScrollOffset(tester);

      await tester.tap(_tile(114));
      await tester.pumpAndSettle();
      expect(find.text('تفاصيل السورة'), findsOneWidget);
      expect(visibleText('حلقة الفجر'), findsOneWidget);
      expect(
          server
              .requestsTo('/students/me/progress/surahs/114')
              .single
              .queryParameters['circle_id'],
          'fajr');
      await tester.tap(find.byKey(const Key('progressBack')));
      await tester.pumpAndSettle();

      expect(progressScrollOffset(tester), offset);
      expect(_tile(114), findsOneWidget);
      expect(_tile(99), findsNothing, reason: 'the search is still applied');
      expect(server.requestsTo('/students/me/progress'), hasLength(1));
    });

    for (final (scale, columns) in [(1.4, 2), (1.5, 1)]) {
      testWidgets('text scale $scale shows $columns column(s)', (tester) async {
        await pumpProgress(tester, FakeProgressServer(), textScale: scale);
        await _openTab(tester, 'map');
        // At 1.5 the second tile may sit below the fold, so measure the first.
        final isFullWidth = tester.getSize(_tile(1)).width > 300;

        expect(isFullWidth, columns == 1);
        // Arabic starts on the right.
        if (columns == 2) {
          expect(tester.getTopLeft(_tile(1)).dx,
              greaterThan(tester.getTopLeft(_tile(2)).dx));
        }
      });
    }

    testWidgets('a tile speaks name, status and coverage as one button',
        (tester) async {
      final semantics = tester.ensureSemantics();
      final server = FakeProgressServer()
        ..surahs = {
          2: surahJson(2, status: 'memorized', covered: 100, percent: 34.97),
        };
      await pumpProgress(tester, server, rtl: false);
      await _openTab(tester, 'map');

      final tile = tester.getSemantics(_tile(2)).getSemanticsData();
      expect(
          tile.label,
          allOf(
              contains('Al-Baqarah'), contains('Memorized'), contains('35%')));
      expect(tile.flagsCollection.isButton, isTrue);
      semantics.dispose();
    });
  });

  group('My Progress recitations', () {
    testWidgets('names both ends of a recitation across Surahs',
        (tester) async {
      final long =
          recitationJson('r1', surah: 78, from: 1, to: 20, toSurah: 79);
      final server = FakeProgressServer()
        ..recitations = [long]
        ..sessions = [
          sessionJson('s1', recitations: [long]),
        ];
      await pumpProgress(tester, server);
      await _openTab(tester, 'recitations');
      expect(visibleText('النبأ 1 – النازعات 20'), findsOneWidget);

      await tester.tap(find.byKey(const Key('recitation-r1')));
      await tester.pumpAndSettle();
      expect(visibleText('النبأ 1 – النازعات 20'), findsOneWidget);
      expect(visibleText('عرض سورة النبأ'), findsOneWidget);
    });

    testWidgets('lists every recitation with its grade and opens one',
        (tester) async {
      final ungraded = recitationJson('r1', grade: null);
      final server = FakeProgressServer()
        ..recitations = [ungraded]
        ..sessions = [
          sessionJson('s1', recitations: [
            ungraded,
            recitationJson('r2',
                type: 'new_memorization', grade: 'needs_review'),
          ]),
          sessionJson('s2'),
        ];
      await pumpProgress(tester, server);
      await _openTab(tester, 'recitations');

      expect(visibleText('التقييم: لم تُقيّم بعد'), findsOneWidget);
      expect(visibleText('التقييم: يحتاج مراجعة'), findsOneWidget);
      expect(visibleText('حفظ جديد، حلقة الفجر، 17 ديسمبر'), findsOneWidget);

      await tester.tap(find.byKey(const Key('recitation-r1')));
      await tester.pumpAndSettle();
      expect(find.text('تفاصيل التلاوة'), findsOneWidget);
    });

    testWidgets('loads the next page near the end, and retries a failed one',
        (tester) async {
      var failNextPage = true;
      final server = FakeProgressServer();
      server.onRequest = (request) {
        if (request.path != _history) return null;
        if (request.queryParameters['cursor'] == null) {
          return pageJson([
            for (var i = 0; i < 10; i++)
              sessionJson('s$i', recitations: [recitationJson('r$i')]),
          ], next: 'page-2');
        }
        if (failNextPage) throw Exception('offline');
        return pageJson([
          sessionJson('s10', recitations: [recitationJson('r10')]),
        ]);
      };
      await pumpProgress(tester, server);
      await _openTab(tester, 'recitations');
      final retry = find.byKey(const Key('progressPageRetry'));
      await scrollProgressTo(tester, retry);
      final offset = progressScrollOffset(tester);

      expect(find.byKey(const Key('recitation-r9')), findsOneWidget);
      failNextPage = false;
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(progressScrollOffset(tester), closeTo(offset, 100),
          reason: 'Retry must not send the student back to the top');
      await scrollProgressTo(tester, find.byKey(const Key('recitation-r10')));

      expect(find.byKey(const Key('recitation-r9')), findsOneWidget);
      expect(retry, findsNothing);
    });

    testWidgets('short pages keep loading until the screen is full',
        (tester) async {
      final server = FakeProgressServer();
      server.onRequest = (request) {
        if (request.path != _history) return null;
        final page =
            int.parse(request.queryParameters['cursor'] as String? ?? '0');
        return pageJson([
          sessionJson('s$page', recitations: [recitationJson('r$page')]),
        ], next: page == 2 ? null : '${page + 1}');
      };
      await pumpProgress(tester, server);
      await _openTab(tester, 'recitations');

      expect(find.byKey(const Key('recitation-r2')), findsOneWidget);
    });
  });

  group('My Progress failures', () {
    testWidgets('offline explains the connection, and Retry keeps the search',
        (tester) async {
      var online = true;
      final server = FakeProgressServer();
      server.onRequest =
          (_) => online ? null : throw Exception('connection lost');
      await pumpProgress(tester, server);
      online = false;
      await _openTab(tester, 'map');
      expect(find.text('لا يوجد اتصال'), findsOneWidget);
      await tester.enterText(_search, 'الملك');

      online = true;
      await tester.tap(find.byKey(const Key('progressRetry')));
      await tester.pumpAndSettle();

      expect(_tile(67), findsOneWidget);
      expect(_tile(1), findsNothing);
    });

    testWidgets('lost access offers Back instead of Retry', (tester) async {
      final server = FakeProgressServer();
      server.onRequest = (request) => request.path == _history ? 403 : null;
      await pumpProgress(tester, server);

      expect(find.byKey(const Key('progressRetry')), findsNothing);
      await tester.tap(find.byKey(const Key('progressLeave')));
      await tester.pumpAndSettle();
      expect(find.text('origin page'), findsOneWidget);
    });

    testWidgets('access lost between pages hides the loaded rows',
        (tester) async {
      final server = FakeProgressServer();
      server.onRequest = (request) {
        if (request.path != _history) return null;
        return request.queryParameters['cursor'] == null
            ? pageJson([sessionJson('private')], next: 'page-2')
            : 403;
      };
      await pumpProgress(tester, server);

      expect(_session('private'), findsNothing);
      expect(find.byKey(const Key('progressLeave')), findsOneWidget);
    });

    testWidgets('a late 401 of the previous account keeps the new one',
        (tester) async {
      final late401 = Completer<Object?>();
      final server = FakeProgressServer();
      server.onRequest =
          (request) => request.path == _history ? late401.future : null;
      final auth = await pumpProgress(tester, server, settle: false);
      expect(server.requestsTo(_history), hasLength(1));
      server.onRequest = null;
      auth.switchTo('account-b');
      await tester.pumpAndSettle();
      late401.complete(401);
      await tester.pumpAndSettle();

      expect(auth.logoutCalls, 0);
    });

    testWidgets('an expired session signs out', (tester) async {
      final server = FakeProgressServer()..onRequest = (_) => 401;
      final auth = await pumpProgress(tester, server);

      expect(auth.logoutCalls, greaterThan(0));
    });
  });

  // Unfiltered too: there the next account asks for the very same scope.
  for (final filtered in [true, false]) {
    testWidgets(
        'switching account clears data and circles (filtered: $filtered)',
        (tester) async {
      final server = FakeProgressServer()..sessions = [sessionJson('private')];
      final auth = await pumpProgress(tester, server);
      if (filtered) await _chooseCircle(tester, 'حلقة الفجر');
      expect(_session('private'), findsOneWidget);

      final nextAccount = Completer<Object?>();
      server.onRequest = (_) => nextAccount.future;
      auth.switchTo('account-b');
      await tester.pump();
      expect(_session('private'), findsNothing);
      await tester.pump(const Duration(milliseconds: 100));

      expect(visibleText('حلقة الفجر'), findsNothing);
      final request = server.requestsTo(_history).last;
      expect(request.headers['X-Halaqaty-Session-ID'], 'account-b');
      expect(request.queryParameters, isNot(contains('circle_id')));
      nextAccount.complete(404);
      await tester.pumpAndSettle();
    });
  }

  for (final rtl in [true, false]) {
    testWidgets('every tab fits a small phone at 200% text (rtl: $rtl)',
        (tester) async {
      final server = FakeProgressServer()
        ..sessions = [
          sessionJson('s1',
              circleName: 'حلقة طويلة الاسم جدًا لاختبار التفاف النص',
              recitations: [recitationJson('r1', surah: 2, to: 286)]),
        ];
      await pumpProgress(tester, server,
          rtl: rtl, textScale: 2, size: const Size(320, 640));
      for (final tab in ['map', 'recitations', 'attendance']) {
        await tester.ensureVisible(_tab(tab));
        await _openTab(tester, tab);
        expect(tester.takeException(), isNull);
        expect(tester.getSize(_tab(tab)).height, greaterThanOrEqualTo(48));
        expect(_tab(tab).hitTestable(), findsOneWidget);
      }
    });
  }
}

/// A new wait shows nothing at first, so there is no frame to settle on until
/// its content comes.
Future<void> _settleAfterLoading(WidgetTester tester) async {
  // The page answers first, then its excuses.
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  await tester.pumpAndSettle();
}
