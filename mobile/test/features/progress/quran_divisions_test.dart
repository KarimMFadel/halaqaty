import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/progress/domain/quran_divisions.dart';

import '../../widget/progress/progress_test_app.dart';

void main() {
  final divisions = QuranDivisions.fromJson(quranDivisionsJson());

  group('QuranDivisions', () {
    test('takes a Juz from its first Ayah to its last', () {
      final first = divisions.at(DivisionLevel.juz).first;

      expect(first.number, 1);
      expect(first.nameArabic, 'الفاتحة');
      expect(first.range, (surahId: 1, fromAyah: 1, toSurahId: 2, toAyah: 141));
    });

    test('takes the last Juz across its 37 Surahs', () {
      final last = divisions.at(DivisionLevel.juz).last;

      expect(last.number, 30);
      expect(last.range, (surahId: 78, fromAyah: 1, toSurahId: 114, toAyah: 6));
    });

    test("cuts a Surah where a Rub' ends", () {
      final quarters = divisions.at(DivisionLevel.rub);

      expect(quarters.map((quarter) => quarter.number),
          [for (var n = 1; n <= 8; n++) n, for (var n = 233; n <= 240; n++) n]);
      expect(quarters[1].range,
          (surahId: 2, fromAyah: 26, toSurahId: 2, toAyah: 43));
      expect(quarters.last.range,
          (surahId: 100, fromAyah: 9, toSurahId: 114, toAyah: 6));
      expect(quarters.last.nameArabic, isNull);
    });

    test('does not depend on the order of the segments', () {
      final json = quranDivisionsJson();
      json['segments'] = (json['segments'] as List<Json>).reversed.toList();
      final reversed = QuranDivisions.fromJson(json).at(DivisionLevel.juz);

      expect(reversed.first.range,
          (surahId: 1, fromAyah: 1, toSurahId: 2, toAyah: 141));
    });
  });
}
