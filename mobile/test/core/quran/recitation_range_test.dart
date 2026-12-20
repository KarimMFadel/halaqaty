import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/quran/quran_surahs.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';

import '../../widget/progress/progress_test_app.dart';

void main() {
  test('the Surah list matches the database seed', () {
    final seed =
        File('../backend/migrations/000017_recitation_queue_system.up.sql')
            .readAsStringSync();
    final rows = RegExp(r"\((\d+), '((?:[^']|'')+)', '((?:[^']|'')+)', (\d+)\)")
        .allMatches(seed)
        .toList();

    expect(rows, hasLength(114));
    expect([
      for (final (index, surah) in quranSurahs.indexed)
        (index + 1, surah.nameArabic, surah.nameTransliterated, surah.ayahCount)
    ], [
      for (final row in rows)
        (
          int.parse(row[1]!),
          row[2]!.replaceAll("''", "'"),
          row[3]!.replaceAll("''", "'"),
          int.parse(row[4]!),
        )
    ]);
    expect(quranSurahs.fold(0, (sum, surah) => sum + surah.ayahCount), 6236);
  });

  group('RecitationRange', () {
    const long = (surahId: 78, fromAyah: 1, toSurahId: 114, toAyah: 6);
    const short = (surahId: 2, fromAyah: 26, toSurahId: 2, toAyah: 43);

    test('names the end Surah only when it differs', () {
      expect(withoutIsolates(long.text(rtl: true)), 'النبأ 1 – الناس 6');
      expect(withoutIsolates(long.text(rtl: false)), 'An-Naba 1 – An-Nas 6');
      expect(withoutIsolates(short.text(rtl: true)), 'البقرة 26–43');
    });

    test('never breaks a Surah name at its hyphen', () {
      final painter = TextPainter(
        text: TextSpan(
            text: long.text(rtl: false), style: const TextStyle(fontSize: 10)),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: 85);
      addTearDown(painter.dispose);
      final text = painter.plainText;
      var offset = 0;
      final lines = <String>[];
      while (offset < text.length) {
        final line = painter.getLineBoundary(TextPosition(offset: offset));
        lines.add(withoutIsolates(text.substring(line.start, line.end)).trim());
        offset = line.end > offset ? line.end : offset + 1;
      }

      expect(lines.length, greaterThan(1));
      expect(lines.where((line) => line.endsWith('-')), isEmpty);
    });

    test('keeps the payload of one Surah unchanged', () {
      expect(short.toJson(), {'surah_id': 2, 'from_ayah': 26, 'to_ayah': 43});
      expect(recitationRangeFromJson(short.toJson()), short);
      expect(recitationRangeFromJson(long.toJson()), long);
    });
  });
}
