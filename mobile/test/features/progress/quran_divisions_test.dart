import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/progress/domain/quran_divisions.dart';

import '../../widget/progress/progress_test_app.dart';

List<(int, int, int)> _ranges(QuranDivision division) => [
      for (final range in division.ranges)
        (range.surahId, range.ayahs.from, range.ayahs.to),
    ];

void main() {
  final divisions = QuranDivisions.fromJson(quranDivisionsJson());

  group('QuranDivisions', () {
    test('joins adjacent segments of one Surah into one range', () {
      final first = divisions.at(DivisionLevel.juz).first;

      expect(first.number, 1);
      expect(first.nameArabic, 'الم');
      expect(_ranges(first), [(1, 1, 7), (2, 1, 141)]);
    });

    test('lists one range per Surah of the last Juz', () {
      final last = divisions.at(DivisionLevel.juz).last;

      expect(last.number, 30);
      expect(last.ranges, hasLength(37));
      expect(_ranges(last).first, (78, 1, 40));
      expect(_ranges(last), contains((100, 1, 11)),
          reason: "the last Rub' starts inside this Surah");
    });

    test("cuts a Surah where a Rub' ends", () {
      final quarters = divisions.at(DivisionLevel.rub);

      expect(quarters.map((quarter) => quarter.number),
          [for (var n = 1; n <= 8; n++) n, for (var n = 233; n <= 240; n++) n]);
      expect(_ranges(quarters[1]), [(2, 26, 43)]);
      expect(_ranges(quarters.last).first, (100, 9, 11));
      expect(quarters.last.nameArabic, isNull);
    });

    test('never joins Ayahs that are not adjacent', () {
      final json = quranDivisionsJson();
      (json['segments'] as List<Json>)
          .removeWhere((segment) => segment['rub'] == 3);

      expect(
          _ranges(QuranDivisions.fromJson(json).at(DivisionLevel.hizb).first),
          [(1, 1, 7), (2, 1, 43), (2, 60, 74)]);
    });

    test('does not depend on the order of the segments', () {
      final json = quranDivisionsJson();
      json['segments'] = (json['segments'] as List<Json>).reversed.toList();
      final reversed = QuranDivisions.fromJson(json).at(DivisionLevel.juz);

      expect(_ranges(reversed.first), [(1, 1, 7), (2, 1, 141)]);
    });
  });
}
