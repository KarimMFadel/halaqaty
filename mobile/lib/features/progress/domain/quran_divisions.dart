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

/// Consecutive Ayahs of one Surah.
class SurahRange {
  const SurahRange({
    required this.surahId,
    required this.nameArabic,
    required this.nameTransliterated,
    required this.ayahs,
  });

  final int surahId;
  final String nameArabic;
  final String nameTransliterated;
  final AyahRange ayahs;

  bool _isFollowedBy(SurahRange next) =>
      next.surahId == surahId && next.ayahs.from == ayahs.to + 1;

  SurahRange _through(int lastAyah) => SurahRange(
        surahId: surahId,
        nameArabic: nameArabic,
        nameTransliterated: nameTransliterated,
        ayahs: (from: ayahs.from, to: lastAyah),
      );
}

/// One division with the range it covers in each of its Surahs.
typedef QuranDivision = ({
  int number,
  String? nameArabic,
  List<SurahRange> ranges,
});

typedef _Segment = ({SurahRange range, Map<DivisionLevel, int> numbers});

/// Where every division starts and ends.
class QuranDivisions {
  QuranDivisions._(this._juzNames, this._segments);

  final List<String> _juzNames;

  /// In Mushaf order.
  final List<_Segment> _segments;

  /// The divisions of [level], with adjacent segments of a Surah joined.
  List<QuranDivision> at(DivisionLevel level) {
    final rangesByNumber = <int, List<SurahRange>>{};
    for (final (:range, :numbers) in _segments) {
      final ranges = rangesByNumber.putIfAbsent(numbers[level]!, () => []);
      if (ranges.isNotEmpty && ranges.last._isFollowedBy(range)) {
        ranges.last = ranges.last._through(range.ayahs.to);
      } else {
        ranges.add(range);
      }
    }
    return [
      for (final MapEntry(key: number, value: ranges) in rangesByNumber.entries)
        (
          number: number,
          nameArabic: level == DivisionLevel.juz ? _juzNames[number - 1] : null,
          ranges: ranges,
        ),
    ];
  }

  factory QuranDivisions.fromJson(Map<String, dynamic> json) =>
      QuranDivisions._(
        (json['juz_names'] as List<dynamic>).cast<String>(),
        parseProgressList(json['segments'], _segmentFromJson)
          ..sort((a, b) => switch (a.range.surahId - b.range.surahId) {
                0 => a.range.ayahs.from - b.range.ayahs.from,
                final surahs => surahs,
              }),
      );

  static _Segment _segmentFromJson(Map<String, dynamic> json) => (
        range: SurahRange(
          surahId: json['surah_id'] as int,
          nameArabic: json['surah_name_arabic'] as String,
          nameTransliterated: json['surah_name_transliterated'] as String,
          ayahs: (from: json['from_ayah'] as int, to: json['to_ayah'] as int),
        ),
        numbers: {
          for (final level in DivisionLevel.values)
            level: json[level.name] as int,
        },
      );
}
