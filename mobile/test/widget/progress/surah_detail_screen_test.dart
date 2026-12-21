import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'progress_test_app.dart';

const _path = '/students/me/progress/surahs/2';

void main() {
  testWidgets('shows status, coverage, ranges and reminder from the server',
      (tester) async {
    final server = FakeProgressServer();
    server.onRequest = (request) => request.path != _path
        ? null
        : surahDetailJson(
            surahJson(2,
                status: 'memorized',
                covered: 101,
                percent: 35.3,
                stale: true,
                revisedAt: '2026-11-01T18:00:00Z'),
            covered: [
              {'from_ayah': 1, 'to_ayah': 99},
              {'from_ayah': 120, 'to_ayah': 120},
              {'from_ayah': 286, 'to_ayah': 286},
            ],
            assessments: [
              assessmentJson(outcome: 'deferred'),
              assessmentJson(),
            ],
          );
    await pumpProgress(tester, server, location: '/progress/surahs/2');

    expect(visibleText('سورة البقرة، كل الحلقات'), findsOneWidget);
    expect(visibleText('101 من 286 آية، 35%'), findsOneWidget);
    expect(visibleText('مسموع: 1–99، 120، 286'), findsOneWidget);
    expect(visibleText('متبقٍ: 100–119، 121–285'), findsOneWidget);
    expect(visibleText('آخر مراجعة'), findsOneWidget);
    expect(visibleText('1 نوفمبر'), findsOneWidget);
    expect(visibleText('وتبقى السورة محفوظة'), findsOneWidget);
    await scrollProgressTo(tester, visibleText('لا توجد تلاوات لهذه السورة'));
    expect(visibleText('مؤجل'), findsOneWidget);
    expect(visibleText('المعلم: أحمد، حلقة الفجر، 9 نوفمبر'), findsNWidgets(2));
    expect(find.textContaining('تقييم الحفظ'), findsNothing,
        reason: 'a student cannot assess');
  });

  for (final (rtl, note) in [
    (true, 'المعلم: مستخدم محذوف، حلقة الفجر، 9 نوفمبر'),
    (false, 'Teacher: Deleted user · حلقة الفجر · November 9'),
  ]) {
    testWidgets('an erased teacher reads as a deleted user, rtl: $rtl',
        (tester) async {
      final server = FakeProgressServer();
      server.onRequest = (request) => request.path != _path
          ? null
          : surahDetailJson(surahJson(2),
              assessments: [assessmentJson(teacherName: null)]);
      await pumpProgress(tester, server,
          location: '/progress/surahs/2', rtl: rtl);

      expect(visibleText(note), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('an untouched Surah shows zero coverage and no ranges',
      (tester) async {
    await pumpProgress(tester, FakeProgressServer(),
        location: '/progress/surahs/2', rtl: false);

    expect(visibleText('0 of 286 Ayahs · 0%'), findsOneWidget);
    expect(visibleText('Remaining'), findsNothing);
    expect(visibleText('Last revised'), findsNothing);
    expect(visibleText('No assessments yet.'), findsOneWidget);
    expect(visibleText('No recitations for this Surah yet.'), findsOneWidget);
  });

  testWidgets('a failed page keeps loaded recitations and can be retried',
      (tester) async {
    var online = false;
    final server = FakeProgressServer();
    server.onRequest = (request) {
      if (request.path != _path) return null;
      final surah = surahJson(2, status: 'in_progress', covered: 10);
      if (request.queryParameters['cursor'] == null) {
        return surahDetailJson(surah,
            recitations: [recitationJson('r1', surah: 2)], next: 'page-2');
      }
      return online
          ? surahDetailJson(surah,
              recitations: [recitationJson('r2', surah: 2)])
          : 500;
    };
    await pumpProgress(tester, server, location: '/progress/surahs/2');
    final retry = find.byKey(const Key('progressPageRetry'));
    await scrollProgressTo(tester, retry);
    expect(find.byKey(const Key('recitation-r1')), findsOneWidget);

    online = true;
    await tester.tap(retry);
    await tester.pumpAndSettle();
    await scrollProgressTo(tester, find.byKey(const Key('recitation-r2')));
    expect(find.byKey(const Key('recitation-r1')), findsOneWidget);
    expect(retry, findsNothing);
  });

  testWidgets('a 40-day-old revision is not due unless the server says so',
      (tester) async {
    final server = FakeProgressServer()
      ..surahs = {
        2: surahJson(2,
            status: 'memorized',
            covered: 100,
            revisedAt: DateTime.now()
                .toUtc()
                .subtract(const Duration(days: 40, hours: 1))
                .toIso8601String()),
      };
    await pumpProgress(tester, server, location: '/progress/surahs/2');

    expect(visibleText('آخر مراجعة منذ 40 يومًا'), findsOneWidget);
    expect(visibleText('حان وقت المراجعة'), findsNothing);
  });

  testWidgets('the newest page decides the summary', (tester) async {
    final server = FakeProgressServer();
    server.onRequest = (request) {
      if (request.path != _path) return null;
      final isFirst = request.queryParameters['cursor'] == null;
      return surahDetailJson(
        surahJson(2,
            status: isFirst ? 'in_progress' : 'memorized',
            covered: isFirst ? 10 : 20),
        recitations: [recitationJson(isFirst ? 'r1' : 'r2', surah: 2)],
        next: isFirst ? 'page-2' : null,
      );
    };
    await pumpProgress(tester, server, location: '/progress/surahs/2');

    expect(server.requestsTo(_path), hasLength(2));
    expect(visibleText('20 من 286 آية'), findsOneWidget);
    expect(visibleText('محفوظة'), findsOneWidget);
    expect(visibleText('قيد الحفظ'), findsNothing);
  });

  testWidgets('an unknown status or decision is neutral', (tester) async {
    final server = FakeProgressServer();
    server.onRequest = (request) => request.path != _path
        ? null
        : surahDetailJson(surahJson(2, status: 'mastered'),
            assessments: [assessmentJson(outcome: 'retake')]);
    await pumpProgress(tester, server, location: '/progress/surahs/2');

    expect(visibleText('حالة غير معروفة'), findsOneWidget);
    expect(visibleText('قرار غير معروف'), findsOneWidget);
  });
}
