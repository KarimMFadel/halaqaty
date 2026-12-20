import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_models.dart';

/// Divisions of the Medina Mushaf. The names are the contract's `level` values.
enum DivisionLevel { juz, hizb, rub }

/// The student's coverage of one division, as the server calculated it.
class DivisionCoverage {
  const DivisionCoverage({
    required this.number,
    required this.nameArabic,
    required this.ayahCount,
    required this.coveredAyahs,
    required this.coveragePercent,
  });

  final int number;

  /// Set for a Juz only.
  final String? nameArabic;
  final int ayahCount;
  final int coveredAyahs;
  final double coveragePercent;

  factory DivisionCoverage.fromJson(Map<String, dynamic> json) =>
      DivisionCoverage(
        number: json['number'] as int,
        nameArabic: json['name_arabic'] as String?,
        ayahCount: json['ayah_count'] as int,
        coveredAyahs: json['covered_ayahs'] as int,
        coveragePercent: (json['coverage_percent'] as num).toDouble(),
      );
}

/// One division, from its first Ayah to its last.
typedef QuranDivision = ({
  int number,
  String? nameArabic,
  RecitationRange range,
});

/// Consecutive Ayahs of one Surah, inside one Rub'.
typedef _Segment = ({
  int surahId,
  int fromAyah,
  int toAyah,
  Map<DivisionLevel, int> numbers,
});

/// Where every division starts and ends.
class QuranDivisions {
  QuranDivisions._(this._juzNames, this._segments);

  final List<String> _juzNames;

  /// In Mushaf order.
  final List<_Segment> _segments;

  List<QuranDivision> at(DivisionLevel level) {
    final ends = <int, ({_Segment first, _Segment last})>{};
    for (final segment in _segments) {
      final number = segment.numbers[level]!;
      ends[number] = (first: ends[number]?.first ?? segment, last: segment);
    }
    return [
      for (final MapEntry(key: number, value: (:first, :last)) in ends.entries)
        (
          number: number,
          nameArabic: level == DivisionLevel.juz ? _juzNames[number - 1] : null,
          range: (
            surahId: first.surahId,
            fromAyah: first.fromAyah,
            toSurahId: last.surahId,
            toAyah: last.toAyah,
          ),
        ),
    ];
  }

  factory QuranDivisions.fromJson(Map<String, dynamic> json) =>
      QuranDivisions._(
        (json['juz_names'] as List<dynamic>).cast<String>(),
        parseProgressList(json['segments'], _segmentFromJson)
          ..sort((a, b) => switch (a.surahId - b.surahId) {
                0 => a.fromAyah - b.fromAyah,
                final surahs => surahs,
              }),
      );

  static _Segment _segmentFromJson(Map<String, dynamic> json) => (
        surahId: json['surah_id'] as int,
        fromAyah: json['from_ayah'] as int,
        toAyah: json['to_ayah'] as int,
        numbers: {
          for (final level in DivisionLevel.values)
            level: json[level.name] as int,
        },
      );
}
