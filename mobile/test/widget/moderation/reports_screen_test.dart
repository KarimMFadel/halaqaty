import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/moderation_routes.dart';

import '../../helpers/fake_moderation_server.dart';
import '../../helpers/small_phone.dart';

void main() {
  testWidgets('open and reviewed reports are apart, and teachers are marked',
      (tester) async {
    final server = FakeModerationServer(reports: [
      reportJson('r1', role: 'teacher', name: 'يوسف علي'),
      reportJson('r2', name: 'خالد عمر'),
      reportJson('r3',
          role: 'supervisor', name: 'مريم أحمد', outcome: 'warned'),
    ]);
    await pumpModeration(tester, server, staffReportsPath);
    expect(find.text('البلاغات'), findsOneWidget);
    Finder inRow(String id, String text) => find.descendant(
        of: find.byKey(Key('report-$id')), matching: find.text(text));
    expect(inRow('r1', 'من معلم'), findsOneWidget);
    expect(inRow('r2', 'خالد عمر'), findsOneWidget);
    expect(find.text('من طالب'), findsNothing);
    expect(find.byKey(const Key('report-r3')), findsNothing);

    await tapInView(tester, find.byKey(const Key('progressTab-reviewed')));
    expect(inRow('r3', 'من مشرف'), findsOneWidget);
    expect(inRow('r3', 'تحذير'), findsOneWidget);
    expect(find.byKey(const Key('report-r1')), findsNothing);
  });

  testWidgets('English shows a nameless person and an empty tab',
      (tester) async {
    await pumpModeration(
        tester,
        FakeModerationServer(
            reports: [reportJson('r1', role: 'teacher', name: null)]),
        staffReportsPath,
        rtl: false);
    expect(find.text('Member'), findsOneWidget);
    expect(find.text('Abuse or harassment'), findsOneWidget);
    expect(find.text('From a teacher'), findsOneWidget);
    await tapInView(tester, find.byKey(const Key('progressTab-reviewed')));
    expect(find.text('No reviewed reports yet'), findsOneWidget);
  });

  testWidgets('loads the next pages while scrolling', (tester) async {
    final server = FakeModerationServer(
        reports: [for (var i = 0; i < 12; i++) reportJson('$i')])
      ..pageSize = 5;
    await pumpModeration(tester, server, staffReportsPath);
    await tester.scrollUntilVisible(find.byKey(const Key('report-11')), 300,
        scrollable: find
            .descendant(
                of: find.byKey(const Key('progressContent')),
                matching: find.byType(Scrollable))
            .first);
    expect(server.calls.map((call) => call.queryParameters['cursor']),
        [null, '5', '10']);
  });

  testWidgets('a lost connection offers Retry, and pulling down refreshes',
      (tester) async {
    final server = FakeModerationServer()
      ..onCall = (_) => throw Exception('offline');
    await pumpModeration(tester, server, staffReportsPath);
    expect(find.text('لا يوجد اتصال'), findsOneWidget);

    server.onCall = null;
    await tapInView(tester, find.byKey(const Key('progressRetry')));
    expect(find.text('لا توجد بلاغات تنتظر المراجعة'), findsOneWidget);

    server.reports.add(reportJson('new'));
    await tester.fling(
        find.byKey(const Key('progressContent')), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('report-new')), findsOneWidget);
  });

  testWidgets('a person who is not app staff sees nothing', (tester) async {
    await pumpModeration(
        tester,
        FakeModerationServer(reports: [reportJson('r1')])
          ..onCall = (_) => (status: 403, code: 'ERR_FORBIDDEN'),
        staffReportsPath);
    expect(find.text('هذه البيانات غير متاحة'), findsOneWidget);
    expect(find.text('أحمد محمد'), findsNothing);
  });

  testWidgets('a decided report leaves the open list', (tester) async {
    await pumpModeration(tester,
        FakeModerationServer(reports: [reportJson('r1')]), staffReportsPath);
    await tapInView(tester, find.byKey(const Key('report-r1')));
    await tapInView(tester, find.byKey(const Key('reportDismiss')));
    await tapInView(tester, find.byKey(const Key('moderationConfirm')));
    await tapInView(tester, find.byKey(const Key('progressBack')));
    expect(find.text('لا توجد بلاغات تنتظر المراجعة'), findsOneWidget);
  });

  for (final direction in TextDirection.values) {
    testWidgets('fits 320dp at 200% text (${direction.name})', (tester) async {
      await useSmallPhone(tester);
      await pumpModeration(
          tester,
          FakeModerationServer(reports: [
            reportJson('r1',
                role: 'supervisor', name: 'عبد الرحمن بن عبد العزيز الأنصاري')
          ]),
          staffReportsPath,
          builder: largeText(direction));
      await expectReachable(tester, find.byKey(const Key('report-r1')));
      await tapReachable(tester, find.byKey(const Key('progressTab-reviewed')));
    });
  }
}
