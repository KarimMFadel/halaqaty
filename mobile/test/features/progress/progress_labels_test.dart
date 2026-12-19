import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_models.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';

/// Horizontal position of the first [part] once [text] is laid out.
double _left(String text, String part, TextDirection direction) {
  final painter =
      TextPainter(text: TextSpan(text: text), textDirection: direction)
        ..layout();
  final start = text.indexOf(part);
  return painter
      .getBoxesForSelection(
          TextSelection(baseOffset: start, extentOffset: start + part.length))
      .first
      .left;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const arabic = ProgressLabels(rtl: true, timezone: 'UTC');
  const english = ProgressLabels(rtl: false, timezone: 'UTC');

  test('Ayah ranges run right to left in Arabic, left to right in English', () {
    for (final (labels, direction) in [
      (arabic, TextDirection.rtl),
      (english, TextDirection.ltr),
    ]) {
      final isArabic = direction == TextDirection.rtl;
      final range = labels.ayahs(34, 57);
      expect(_left(range, '34', direction) > _left(range, '57', direction),
          isArabic);
      final ranges = labels.ranges([(from: 34, to: 57), (from: 68, to: 92)]);
      expect(_left(ranges, '34', direction) > _left(ranges, '92', direction),
          isArabic);
    }
  });

  for (final (days, expected) in [
    (0, 'أقل من يوم'),
    (1, 'يوم'),
    (2, 'يومين'),
    (3, '3 أيام'),
    (10, '10 أيام'),
    (11, '11 يومًا'),
    (99, '99 يومًا'),
    (100, '100 يوم'),
    (102, '102 يوم'),
    (103, '103 أيام'),
    (110, '110 أيام'),
    (111, '111 يومًا'),
    (200, '200 يوم'),
  ]) {
    test('$days days read "$expected"', () {
      final revision = LastRevision(
        at: DateTime.now().subtract(Duration(days: days, hours: 1)),
        isAssessment: false,
      );
      expect(arabic.lastRevision(revision), 'آخر مراجعة منذ $expected');
    });
  }

  for (final (ayahs, expected) in [
    (7, '0 من 7 آيات، 0%'),
    (11, '0 من 11 آية، 0%'),
    (200, '0 من 200 آية، 0%'),
    (206, '0 من 206 آيات، 0%'),
  ]) {
    test('coverage of $ayahs Ayahs reads "$expected"', () {
      expect(
          arabic.coverage(SurahProgress(
            surahId: 1,
            nameArabic: '',
            nameTransliterated: '',
            ayahCount: ayahs,
            status: SurahStatus.notStarted,
            isStale: false,
            coveredAyahs: 0,
            coveragePercent: 0,
          )),
          expected);
    });
  }
}
