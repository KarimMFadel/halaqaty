import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/session_summary_app.dart';
import '../../helpers/small_phone.dart';
import '../progress/progress_test_app.dart';

void main() {
  for (final rtl in [true, false]) {
    final language = rtl ? 'Arabic' : 'English';
    testWidgets('lists who recited, then who did not, by name ($language)',
        (tester) async {
      await SessionSummaryApp().pump(tester, rtl: rtl, size: _tall);

      expect(
          find.text(rtl ? 'ملخص الجلسة' : 'Session summary'), findsOneWidget);
      expect(visibleText(rtl ? 'سمّعوا: 2 من 5' : 'Recited: 2 of 5'),
          findsOneWidget);
      expect(visibleText(rtl ? 'الخميس 17 ديسمبر' : 'Thursday, December 17'),
          findsOneWidget);
      _expectInOrder(tester, [
        find.text('عمر سالم'),
        find.text('ليلى حسن'),
        find.text(rtl
            ? 'لم يسمّعوا في هذه الجلسة'
            : 'Did not recite in this session'),
        find.text('سارة نبيل'),
        find.text('مريم عادل'),
        find.text('يوسف كمال'),
      ]);
      for (final status
          in rtl ? ['بعذر', 'متأخر', 'غائب'] : ['Excused', 'Late', 'Absent']) {
        expect(find.text(status), findsOneWidget);
      }
    });
  }

  testWidgets('shows every turn in order, and nothing about a missing grade',
      (tester) async {
    await SessionSummaryApp().pump(tester, size: _tall);
    final layla = find.byKey(const Key('attendance-layla'));
    expect(_words(tester, layla).skip(1), [
      'ليلى حسن',
      'حاضر',
      'حفظ جديد',
      'الملك 1–15',
      'ممتاز',
      'مراجعة قريبة',
      'القلم 1–33',
      'تقرير',
    ]);
  });

  testWidgets('says that nobody recited, and still lists attendance',
      (tester) async {
    await (SessionSummaryApp()..turns = []).pump(tester, size: _tall);
    expect(find.text('لم يسمّع أحد في هذه الجلسة'), findsOneWidget);
    expect(find.text('لم يسمّعوا في هذه الجلسة'), findsNothing);
    expect(find.text('ليلى حسن'), findsOneWidget);
  });

  testWidgets('a session from before attendance lists who recited',
      (tester) async {
    await (SessionSummaryApp()..attendance = []).pump(tester, size: _tall);
    expect(find.text('سمّعوا: 2 من 2'), findsOneWidget);
    expect(find.text('غير مسجل'), findsNWidgets(2));
    expect(find.byKey(const Key('attendanceCorrect-layla')), findsNothing);
  });

  testWidgets('a session without any record offers to load again',
      (tester) async {
    final app = SessionSummaryApp();
    final attendance = app.attendance;
    app.attendance = [];
    final turns = app.turns;
    app.turns = [];
    await app.pump(tester, size: _tall);
    expect(find.text('لم تظهر سجلات هذه الجلسة بعد'), findsOneWidget);

    app.attendance = attendance;
    app.turns = turns;
    await tester.tap(find.byKey(const Key('attendanceRetry')));
    await tester.pumpAndSettle();
    expect(find.text('سمّعوا: 2 من 5'), findsOneWidget);
  });

  testWidgets('deleted accounts are last, and not counted', (tester) async {
    final app = SessionSummaryApp();
    app.attendance = [
      attendanceJson(null, null, 'present'),
      ...app.attendance,
    ];
    await app.pump(tester, size: _tall);
    expect(find.text('سمّعوا: 2 من 5'), findsOneWidget);
    _expectInOrder(tester, [
      find.text('يوسف كمال'),
      find.text('حسابات محذوفة'),
      find.text('مستخدم محذوف'),
    ]);
  });

  testWidgets('without the turns nobody is said not to have recited',
      (tester) async {
    final app = SessionSummaryApp()..failures['recitations'] = 500;
    await app.pump(tester, size: _tall);
    expect(find.text('ليلى حسن'), findsOneWidget);
    expect(find.byKey(const Key('attendanceCorrect-layla')), findsOneWidget);
    expect(find.textContaining('يسمّع'), findsNothing);
    expect(find.text('تقرير'), findsNothing);

    app.failures.clear();
    await tester.tap(find.byKey(const Key('progressRefresh')));
    await tester.pumpAndSettle();
    expect(find.text('سمّعوا: 2 من 5'), findsOneWidget);
  });

  testWidgets('without the assignments there is no report', (tester) async {
    final app = SessionSummaryApp()..failures['assignments'] = 500;
    await app.pump(tester, size: _tall);
    expect(find.text('سمّعوا: 2 من 5'), findsOneWidget);
    expect(find.text('تقرير'), findsNothing);

    app.failures.clear();
    await tester.tap(find.byKey(const Key('progressRefresh')));
    await tester.pumpAndSettle();
    expect(find.text('تقرير'), findsNWidgets(5));
  });

  testWidgets('an archived circle shows attendance as before', (tester) async {
    final app = SessionSummaryApp()
      ..failures['recitations'] = 403
      ..failures['assignments'] = 403;
    await app.pump(tester, size: _tall);
    expect(find.text('الحضور'), findsOneWidget);
    expect(find.text('ليلى حسن'), findsOneWidget);
    expect(find.byKey(const Key('progressRefresh')), findsNothing);
    expect(find.text('تقرير'), findsNothing);
  });

  testWidgets('a student gets no summary, and nothing asks for it',
      (tester) async {
    final app = SessionSummaryApp()
      ..attendance = [attendanceJson('teacher', 'ليلى حسن', 'present')];
    await app.pump(tester, isStaff: false);
    expect(find.text('الحضور'), findsOneWidget);
    expect(find.textContaining('سمّع'), findsNothing);
    expect(app.requests.map((request) => request.path),
        isNot(contains(SessionSummaryApp.circlePath)));
  });

  testWidgets('only a current student has a report', (tester) async {
    final app = SessionSummaryApp();
    app.assignments.remove('omar');
    await app.pump(tester, size: _tall);
    expect(find.byKey(const Key('sessionReport-layla')), findsOneWidget);
    expect(find.byKey(const Key('sessionReport-maryam')), findsOneWidget);
    expect(find.byKey(const Key('sessionReport-omar')), findsNothing);
    expect(find.text('عمر سالم'), findsOneWidget);
  });

  testWidgets('a correction still works, and the summary shows it',
      (tester) async {
    final app = SessionSummaryApp();
    await app.pump(tester, size: _tall);
    await tester.tap(find.byKey(const Key('attendanceCorrect-yusuf')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('attendanceReason')), 'حضر');
    await tester.pump();
    app.attendance = [
      for (final record in app.attendance)
        record['user_id'] == 'yusuf'
            ? attendanceJson('yusuf', 'يوسف كمال', 'present', reason: 'حضر')
            : record,
    ];
    await tester.tap(find.byKey(const Key('attendanceSaveCorrection')));
    await tester.pumpAndSettle();
    expect(_words(tester, find.byKey(const Key('attendance-yusuf'))),
        containsAll(['حاضر', 'تم التصحيح: حضر']));
  });

  testWidgets('a mark lasts only while the summary is open', (tester) async {
    final app = SessionSummaryApp();
    await app.pump(tester);
    final mark = find.byKey(const Key('reportShared-layla'));
    await tapInPage(tester, find.byKey(const Key('sessionReport-layla')));
    expect(mark, findsNothing);
    await shareReport(tester);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(mark, findsOneWidget);
    expect(find.byKey(const Key('reportShared-omar')), findsNothing);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await app.open(tester);
    expect(find.byKey(const Key('sessionReport-layla')), findsOneWidget);
    expect(mark, findsNothing);
  });

  for (final rtl in [true, false]) {
    for (final brightness in Brightness.values) {
      testWidgets(
          'fits 320 dp at 200% text (${rtl ? 'rtl' : 'ltr'}, '
          '${brightness.name})', (tester) async {
        final semantics = tester.ensureSemantics();
        await useSmallPhone(tester);
        await SessionSummaryApp().pump(tester,
            rtl: rtl, brightness: brightness, textScale: 2, size: null);
        await tester.scrollUntilVisible(
            find.byKey(const Key('sessionReport-yusuf')), 200,
            scrollable: find.byType(Scrollable).last);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        expect(
            find.bySemanticsLabel(RegExp(rtl
                ? 'تقرير المتابعة: .*يوسف كمال'
                : 'Follow-up report: .*يوسف كمال')),
            findsOneWidget);
        semantics.dispose();
      });
    }
  }
}

/// Holds the whole summary, so that a lazy list builds every row.
const _tall = Size(390, 2400);

List<String> _words(WidgetTester tester, Finder card) => [
      for (final text in tester.widgetList<Text>(
          find.descendant(of: card, matching: find.byType(Text))))
        withoutIsolates(text.data ?? ''),
    ];

void _expectInOrder(WidgetTester tester, List<Finder> finders) {
  final tops = [for (final finder in finders) tester.getTopLeft(finder).dy];
  expect(tops, [...tops]..sort());
}
