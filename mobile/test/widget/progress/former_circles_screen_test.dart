import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'progress_test_app.dart';

const _cutoff = '2026-12-01T15:00:00Z';
const _readOnly = 'للقراءة فقط، السجلات حتى 1 ديسمبر 2026';

FakeProgressServer _formerServer() => FakeProgressServer()
  ..formerCircles = [
    {
      'circle_id': 'fajr',
      'circle_name': 'حلقة الفجر',
      'access_until': _cutoff,
    },
  ]
  ..accessUntil = _cutoff
  ..lastDay = '2026-12-01'
  ..students = [
    studentJson('ahmad', 'أحمد محمد',
        active: null, supportFlag: null, withoutRecitation: null),
  ]
  ..sessions = [
    sessionJson('s1', startedAt: '2026-11-28T17:00:00Z', recitations: [
      recitationJson('r1', grade: null, updatedAfterAccess: true),
    ]),
  ];

Future<void> _open(WidgetTester tester, String key) async {
  final finder = find.byKey(Key(key));
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('opens read-only views bounded by the cutoff', (tester) async {
    await pumpProgress(tester, _formerServer(), location: '/former');
    expect(visibleText('انتهى الوصول في 1 ديسمبر 2026'), findsOneWidget);

    await _open(tester, 'formerCircle-fajr');
    expect(visibleText(_readOnly), findsOneWidget);
    expect(visibleText('آخر 30 يومًا من وصولك'), findsOneWidget);
    expect(visibleText('قد يحتاج إلى دعم'), findsNothing);
    expect(visibleText('عضوًا'), findsNothing);

    await _open(tester, 'circleStudent-ahmad');
    for (final tab in ['attendance', 'map', 'recitations', 'statistics']) {
      await _open(tester, 'progressTab-$tab');
      expect(visibleText(_readOnly), findsOneWidget);
      expect(find.byKey(const Key('progressScope-all')), findsNothing);
      expect(visibleText('حلقة الفجر فقط'), findsNothing);
    }
    // The last full week and the month both end by the day access ended.
    expect(find.text('آخر أسبوع كامل'), findsNWidgets(2));
    expect(visibleText('من 1 ديسمبر إلى 1 ديسمبر 2026'), findsOneWidget);
    expect(find.text('هذا الشهر'), findsNothing);
    await _open(tester, 'statisticsPeriod-lastWeek');
    expect(visibleText('من 21 نوفمبر إلى 27 نوفمبر 2026'), findsOneWidget);

    await _open(tester, 'progressTab-map');
    await _open(tester, 'surahTile-2');
    expect(visibleText(_readOnly), findsOneWidget);
    expect(find.byKey(const Key('assessmentCard')), findsNothing);
  });

  testWidgets('a grade changed after access ended is hidden and explained',
      (tester) async {
    await pumpProgress(tester, _formerServer(), location: '/former');
    await _open(tester, 'formerCircle-fajr');
    await _open(tester, 'circleStudent-ahmad');
    await _open(tester, 'progressTab-recitations');
    expect(visibleText('التقييم والملاحظة مخفيان'), findsOneWidget);
    expect(visibleText('لم تُقيّم بعد'), findsNothing);

    await _open(tester, 'recitation-r1');
    expect(visibleText(_readOnly), findsOneWidget);
    expect(
        find.text(
            'حُدّث التقييم أو الملاحظة بعد انتهاء صلاحية وصولك، لذا أُخفي كلاهما.'),
        findsOneWidget);
    expect(visibleText('لا توجد ملاحظة'), findsNothing);
  });

  testWidgets('explains an empty list', (tester) async {
    await pumpProgress(tester, FakeProgressServer(),
        location: '/former', rtl: false);

    expect(find.text('No former circles'), findsOneWidget);
    await _open(tester, 'progressLeave');
    expect(find.text('origin page'), findsOneWidget);
  });
}
