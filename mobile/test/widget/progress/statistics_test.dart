import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'progress_test_app.dart';

const _stats = '/students/me/progress/stats';
final _week = find.byKey(const Key('statisticsPeriod-lastWeek'));
final _month = find.byKey(const Key('statisticsPeriod-thisMonth'));

Future<void> _openStatistics(
  WidgetTester tester,
  FakeProgressServer server, {
  bool rtl = true,
  double textScale = 1,
  Size size = const Size(390, 844),
}) async {
  await pumpProgress(tester, server,
      rtl: rtl, textScale: textScale, size: size);
  final tab = find.byKey(const Key('progressTab-statistics'));
  await tester.ensureVisible(tab);
  await tester.tap(tab);
  await tester.pumpAndSettle();
}

/// The date ranges requested, without the request that asks for the last day.
Set<(Object?, Object?, Object?)> _requestedPeriods(FakeProgressServer server) =>
    {
      for (final request in server.requestsTo(_stats))
        if (request.queryParameters.containsKey('from_date'))
          (
            request.queryParameters['period'],
            request.queryParameters['from_date'],
            request.queryParameters['to_date'],
          ),
    };

/// Answers with different numbers for the week and the month.
FakeProgressServer _twoPeriods() {
  final server = FakeProgressServer();
  server.onRequest = (request) {
    if (request.path != _stats) return null;
    final query = request.queryParameters;
    final isWeek = query['from_date'] == '2026-12-12';
    return statsJson(
      from: query['from_date'] as String? ?? '2026-10-03',
      to: query['to_date'] as String? ?? '2026-12-19',
      attendance: isWeek ? (2, 3) : (8, 11),
      practice: isWeek ? (1, 2) : (5, 8),
      recitedAyahs: isWeek ? 40 : 250,
      excusedWithout: isWeek ? 0 : 3,
    );
  };
  return server;
}

void main() {
  testWidgets('shows the rates and counts of each period with its dates',
      (tester) async {
    await _openStatistics(tester, _twoPeriods());
    expect(visibleText('من 1 ديسمبر إلى 19 ديسمبر 2026'), findsOneWidget,
        reason: 'this month opens first');
    await tester.tap(_week);
    await tester.pumpAndSettle();

    expect(visibleText('من 12 ديسمبر إلى 18 ديسمبر 2026'), findsOneWidget);
    expect(find.text('67%'), findsOneWidget);
    expect(visibleText('2 من 3 جلسات'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);
    expect(visibleText('1 من جلستين'), findsOneWidget);
    expect(visibleText('خارج النسبة'), findsNothing);
    expect(find.text('40'), findsOneWidget);
    expect(find.text('250'), findsOneWidget,
        reason: 'recited Ayahs always show both periods');

    await tester.tap(_month);
    await tester.pumpAndSettle();
    expect(visibleText('من 1 ديسمبر إلى 19 ديسمبر 2026'), findsOneWidget);
    expect(find.text('73%'), findsOneWidget);
    expect(visibleText('8 من 11 جلسة'), findsOneWidget);
    expect(visibleText('بعذر دون تلاوة، خارج النسبة: 3'), findsOneWidget);
    expect(find.text('40'), findsOneWidget);
  });

  testWidgets("periods follow the student's day, not this device's",
      (tester) async {
    final server = FakeProgressServer()..lastDay = '2031-03-01';
    await _openStatistics(tester, server, rtl: false);

    expect(_requestedPeriods(server), {
      ('week', '2031-02-22', '2031-02-28'),
      ('month', '2031-03-01', '2031-03-01'),
    });
    await tester.tap(_week);
    await tester.pumpAndSettle();
    expect(visibleText('February 22 to February 28, 2031'), findsOneWidget);
  });

  testWidgets('a rate without sessions is not available, never zero',
      (tester) async {
    final server = FakeProgressServer();
    server.onRequest = (request) => request.path != _stats
        ? null
        : statsJson(
            from: '2026-12-12',
            to: '2026-12-18',
            attendance: (0, 0),
            practice: (0, 4));
    await _openStatistics(tester, server, rtl: false);

    expect(find.text('Not available'), findsOneWidget);
    expect(visibleText('0 of 0 sessions'), findsOneWidget);
    expect(find.text('0%'), findsOneWidget, reason: 'a true zero stays zero');
  });

  testWidgets('follows the circle filter', (tester) async {
    final server = FakeProgressServer();
    await _openStatistics(tester, server);
    expect(server.requestsTo(_stats).last.queryParameters,
        isNot(contains('circle_id')));

    await tester.tap(find.byKey(const Key('progressCircleFilter')));
    await tester.pumpAndSettle();
    await tester.tap(visibleText('حلقة الفجر').last);
    await tester.pumpAndSettle();

    expect(server.requestsTo(_stats).last.queryParameters['circle_id'], 'fajr');
  });

  testWidgets('keeps the chosen period when the circle changes and on Retry',
      (tester) async {
    final server = _twoPeriods();
    final answer = server.onRequest!;
    await _openStatistics(tester, server);
    await tester.tap(_week);
    await tester.pumpAndSettle();

    server.onRequest =
        (request) => request.path == _stats ? 500 : answer(request);
    await tester.tap(find.byKey(const Key('progressCircleFilter')));
    await tester.pumpAndSettle();
    await tester.tap(visibleText('حلقة الفجر').last);
    await tester.pumpAndSettle();
    server.onRequest = answer;
    await tester.tap(find.byKey(const Key('progressRetry')));
    await tester.pumpAndSettle();

    expect(find.text('67%'), findsOneWidget);
  });

  testWidgets('fits a 360x740 phone above the navigation bar', (tester) async {
    // The test font is wider than the app's and would wrap every label.
    final cairo = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await cairo.load();
    await _openStatistics(tester, _twoPeriods(), size: const Size(360, 660));

    expect(progressScrollExtent(tester), 0);
  });

  for (final rtl in [true, false]) {
    testWidgets('large text stays readable (rtl: $rtl)', (tester) async {
      await _openStatistics(tester, _twoPeriods(),
          rtl: rtl, textScale: 2, size: const Size(320, 640));

      expect(tester.takeException(), isNull);
      await scrollProgressTo(tester, find.text('250'));
    });
  }
}
