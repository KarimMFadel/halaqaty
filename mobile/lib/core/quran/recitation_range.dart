import 'package:halaqaty_mobile/core/quran/quran_surahs.dart';

/// Continuous Ayahs, in one Surah or across several. Inside one Surah,
/// [toSurahId] equals [surahId].
typedef RecitationRange = ({
  int surahId,
  int fromAyah,
  int toSurahId,
  int toAyah,
});

/// Reads the contract fields, which name the end Surah only when it differs.
RecitationRange recitationRangeFromJson(Map<String, dynamic> json) => (
      surahId: json['surah_id'] as int,
      fromAyah: json['from_ayah'] as int,
      toSurahId: json['to_surah_id'] as int? ?? json['surah_id'] as int,
      toAyah: json['to_ayah'] as int,
    );

extension RecitationRangeFormat on RecitationRange {
  Map<String, dynamic> toJson() => {
        'surah_id': surahId,
        'from_ayah': fromAyah,
        if (toSurahId != surahId) 'to_surah_id': toSurahId,
        'to_ayah': toAyah,
      };

  String text({required bool rtl}) => recitationRangeText(
        rtl: rtl,
        surah: surahName(surahId, rtl: rtl),
        fromAyah: fromAyah,
        endSurah: toSurahId == surahId ? null : surahName(toSurahId, rtl: rtl),
        toAyah: toAyah,
      );
}

/// The name of one of the 114 Surahs.
String surahName(int surahId, {required bool rtl}) {
  final surah = quranSurahs[surahId - 1];
  return rtl ? surah.nameArabic : surah.nameTransliterated;
}

/// "Al-Baqarah 26–43", or both ends when [endSurah] is set:
/// "An-Naba 1 – An-Nas 6".
String recitationRangeText({
  required bool rtl,
  required String surah,
  required int fromAyah,
  required String? endSurah,
  required int toAyah,
}) =>
    endSurah == null
        ? '${unbrokenSurah(surah)} ${ayahNumbers(fromAyah, toAyah, rtl: rtl)}'
        : '${unbrokenSurah(surah)} $fromAyah – ${unbrokenSurah(endSurah)} $toAyah';

/// A word joiner keeps "An-Nas" on one line.
String unbrokenSurah(String surah) =>
    isolatedName(surah.replaceAll('-', '-\u2060'));

/// Keeps a name written in the other script from reordering its neighbours.
String isolatedName(String name) => '\u2068$name\u2069';

/// Ayah numbers in reading order for the language.
String ayahNumbers(int from, int to, {required bool rtl}) =>
    inReadingOrder(from == to ? '$from' : '$from–$to', rtl: rtl);

/// Isolates numbers and the marks between them in one direction.
String inReadingOrder(String numbers, {required bool rtl}) =>
    '${rtl ? '\u2067' : '\u2066'}$numbers\u2069';
