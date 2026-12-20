import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/small_phone.dart';
import 'progress_test_app.dart';

const _longCircle = 'حلقة الفجر لتحفيظ القرآن الكريم للكبار';

/// Records with the longest text each screen shows.
FakeProgressServer _server() {
  final recitation = recitationJson('r1',
      surah: 78,
      toSurah: 114,
      to: 6,
      type: 'new_memorization',
      circleName: _longCircle,
      notes: 'انتبه لأحكام المد، وراجع الصفحة الأخيرة قبل الجلسة القادمة.');
  final server = FakeProgressServer()
    ..recitations = [recitation]
    ..formerCircles = [
      {
        'circle_id': 'fajr',
        'circle_name': _longCircle,
        'access_until': '2026-12-01T15:00:00Z',
      },
    ];
  server.onRequest =
      (request) => request.path != '/students/me/progress/surahs/78'
          ? null
          : surahDetailJson(
              surahJson(78,
                  ayahs: 40,
                  status: 'memorized',
                  covered: 30,
                  stale: true,
                  revisedAt: '2026-11-01T18:00:00Z'),
              covered: [
                {'from_ayah': 1, 'to_ayah': 20},
                {'from_ayah': 31, 'to_ayah': 40},
              ],
              assessments: [
                assessmentJson(outcome: 'needs_revision'),
                assessmentJson(),
              ],
              recitations: [recitation],
            );
  return server;
}

void main() {
  for (final rtl in [true, false]) {
    for (final (screen, location, action, opened) in [
      (
        'recitation detail',
        '/progress/recitations/r1',
        find.text(rtl ? 'عرض سورة النبأ' : 'View An-Naba'),
        rtl ? 'تفاصيل السورة' : 'Surah detail',
      ),
      (
        'Surah detail',
        '/progress/surahs/78',
        find.byKey(const Key('recitation-r1')),
        rtl ? 'تفاصيل التلاوة' : 'Recitation detail',
      ),
      (
        'former circles',
        '/former',
        find.byKey(const Key('formerCircle-fajr')),
        rtl ? 'تقدم الحلقة' : 'Circle progress',
      ),
    ]) {
      testWidgets('$screen fits 320dp at 200% text, rtl: $rtl', (tester) async {
        await useSmallPhone(tester);
        await pumpProgress(tester, _server(),
            location: location, rtl: rtl, textScale: 2, size: smallPhone);

        await scrollProgressTo(tester, action);
        await tapReachable(tester, action);
        expect(find.text(opened), findsOneWidget);
      });
    }
  }
}
