import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/features/notifications/domain/notification_models.dart';
import 'package:halaqaty_mobile/features/notifications/presentation/notification_destination.dart';

import 'progress_test_app.dart';

void main() {
  testWidgets('shows the grade and note, and opens the Surah', (tester) async {
    final server = FakeProgressServer()
      ..recitations = [
        recitationJson('r1',
            surah: 2,
            to: 100,
            notes: 'انتبه لأحكام المد.',
            completedAt: '2026-11-15T23:00:00Z'),
      ];
    await pumpProgress(tester, server, location: '/progress/recitations/r1');

    expect(visibleText('البقرة 1–100'), findsOneWidget);
    expect(
        visibleText('مراجعة قريبة، حلقة الفجر، 16 نوفمبر 2026'), findsOneWidget,
        reason: '23:00 UTC is the next day in Cairo');
    expect(visibleText('ممتاز'), findsOneWidget);
    expect(visibleText('انتبه لأحكام المد.'), findsOneWidget);

    await tester.tap(find.text('عرض السورة'));
    await tester.pumpAndSettle();
    expect(find.text('تفاصيل السورة'), findsOneWidget);
  });

  testWidgets('a missing grade and note are stated, not left blank',
      (tester) async {
    final server = FakeProgressServer()
      ..recitations = [recitationJson('r1', grade: null, notes: '  ')];
    await pumpProgress(tester, server,
        location: '/progress/recitations/r1', rtl: false);

    expect(visibleText('Not graded yet'), findsOneWidget);
    expect(visibleText('No note'), findsOneWidget);
  });

  testWidgets('an unavailable recitation explains itself and offers Back',
      (tester) async {
    await pumpProgress(tester, FakeProgressServer(),
        location: '/progress/recitations/unknown');

    expect(find.text('التلاوة غير متاحة'), findsOneWidget);
    expect(find.byKey(const Key('progressRetry')), findsNothing);
    await tester.tap(find.byKey(const Key('progressLeave')));
    await tester.pumpAndSettle();
    expect(find.text('origin page'), findsOneWidget);
  });

  testWidgets("shows the assignment of the recitation's circle only",
      (tester) async {
    final server = FakeProgressServer()
      ..recitations = [recitationJson('r1')]
      ..myAssignments = [
        for (final (circle, surah) in [('rahma', 78), ('fajr', 2)])
          {
            'circle_id': circle,
            'circle_name': circle,
            'parts': [partJson('new_memorization', rangeJson(surah, 1, 15))],
          },
      ];
    await pumpProgress(tester, server, location: '/progress/recitations/r1');

    expect(find.text('واجبك القادم'), findsOneWidget);
    expect(visibleText('البقرة 1–15'), findsOneWidget);
    expect(visibleText('النبأ'), findsNothing);
    expect(tester.getTopLeft(find.text('واجبك القادم')).dy,
        greaterThan(tester.getBottomLeft(visibleText('ممتاز')).dy));

    server.myAssignments.removeLast();
    await pumpProgress(tester, server, location: '/progress/recitations/r1');
    expect(find.text('واجبك القادم'), findsNothing);
  });

  testWidgets('a tapped grade notice shows the assignment set with the grade',
      (tester) async {
    List<Json> assigned(int surah) => [
          {
            'circle_id': 'fajr',
            'circle_name': 'حلقة الفجر',
            'parts': [partJson('new_memorization', rangeJson(surah, 1, 15))],
          },
        ];
    final server = FakeProgressServer()
      ..recitations = [recitationJson('r1')]
      ..myAssignments = assigned(78);
    await pumpProgress(tester, server);
    expect(visibleText('النبأ 1–15'), findsOneWidget);

    server.myAssignments = assigned(2);
    final context = tester.element(find.text('تقدمي'));
    openNotificationDestination(
      GoRouter.of(context),
      NotificationItem(
        id: 'notice-1',
        type: 'grade_posted',
        title: '',
        body: '',
        source: const NotificationSourceRef(type: 'recitation_log', id: 'r1'),
        createdAt: DateTime.utc(2026),
        isRead: false,
      ),
      invalidate: ProviderScope.containerOf(context, listen: false).invalidate,
    );
    await tester.pumpAndSettle();

    expect(find.text('تفاصيل التلاوة'), findsOneWidget);
    expect(visibleText('البقرة 1–15'), findsOneWidget);
    expect(visibleText('النبأ 1–15'), findsNothing);
  });

  testWidgets('the staff view of a recitation shows no assignment',
      (tester) async {
    final server = FakeProgressServer()
      ..sessions = [
        sessionJson('s1', recitations: [recitationJson('r1')])
      ]
      ..assignments = {
        'ahmad': [partJson('new_memorization', rangeJson(2, 1, 15))]
      };
    await pumpProgress(tester, server, location: '/circle');
    await tester.tap(visibleText('أحمد محمد'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('progressTab-recitations')));
    await tester.pumpAndSettle();
    await scrollProgressTo(tester, find.byKey(const Key('recitation-r1')));
    await tester.tap(find.byKey(const Key('recitation-r1')));
    await tester.pumpAndSettle();

    expect(find.text('تفاصيل التلاوة'), findsOneWidget);
    expect(visibleText('البقرة 1–15'), findsNothing);
    expect(server.requestsTo('/students/me/assignments'), isEmpty);
  });
}
