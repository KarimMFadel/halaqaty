import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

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
    expect(visibleText('مراجعة، حلقة الفجر، 16 نوفمبر 2026'), findsOneWidget,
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
}
