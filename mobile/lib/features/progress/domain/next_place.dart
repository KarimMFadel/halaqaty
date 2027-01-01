import 'package:halaqaty_mobile/core/quran/quran_surahs.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_models.dart';
import 'package:halaqaty_mobile/features/progress/domain/quran_divisions.dart';
import 'package:halaqaty_mobile/features/progress/domain/session_summary.dart';

/// Where a range picker opens when nothing is known.
const RecitationRange firstRange =
    (surahId: 1, fromAyah: 1, toSurahId: 1, toAyah: 7);

/// Where a range picker opens after [last]. It only saves scrolling: nothing
/// is chosen until the teacher confirms it.
///
/// A whole Juz, Hizb, or Rub' leads to the next one of its size once
/// [divisions] are loaded. Otherwise the rest of the Surah follows, then the
/// next Surah. Null after the end of the Quran.
RecitationRange? rangeAfter(RecitationRange last, QuranDivisions? divisions) {
  final surah = last.toSurahId;
  final ayahCount = quranSurahs[surah - 1].ayahCount;
  final endsSurah = last.toAyah >= ayahCount;
  // Some Surahs are also exactly one Rub', such as Al-Qalam. Whoever recited
  // one of them chose a Surah.
  final isOneSurah = endsSurah && last.surahId == surah && last.fromAyah == 1;
  if (divisions != null && !isOneSurah) {
    for (final level in DivisionLevel.values) {
      final all = divisions.at(level);
      final number = all.where((it) => it.range == last).firstOrNull?.number;
      if (number == null) continue;
      final next = all.where((it) => it.number == number + 1).firstOrNull;
      if (next != null) return next.range;
    }
  }
  if (!endsSurah) {
    return (
      surahId: surah,
      fromAyah: last.toAyah + 1,
      toSurahId: surah,
      toAyah: ayahCount,
    );
  }
  if (surah == quranSurahs.length) return null;
  return (
    surahId: surah + 1,
    fromAyah: 1,
    toSurahId: surah + 1,
    toAyah: quranSurahs[surah].ayahCount,
  );
}

/// The student's latest recitation in rounds of [type].
Recitation? lastRecitation(Iterable<SessionHistoryItem> sessions, String type) {
  Recitation? last;
  for (final recitation in sessions.expand((it) => it.recitations)) {
    if (recitation.type != type) continue;
    if (last == null || recitation.completedAt.isAfter(last.completedAt)) {
      last = recitation;
    }
  }
  return last;
}

/// Where the student goes on after [last]. "Repeat" asks for the same range
/// again, as for an open assignment (F-021, Q4).
RecitationRange? placeAfter(Recitation? last, QuranDivisions? divisions) =>
    switch (last) {
      null => null,
      Recitation(grade: 'repeat') => last.range,
      _ => rangeAfter(last.range, divisions),
    };

/// The circle's latest round of [type], from the turns of its [sessions],
/// newest session first and oldest turn first.
///
/// The server keeps what each student recited, not the round's own range. Most
/// students recite the round's range, so the most common one stands for it; the
/// later one when several are equally common.
RecitationRange? lastRoundRange(
    Iterable<List<SessionTurn>> sessions, String type) {
  for (final turns in sessions) {
    final counts = <RecitationRange, int>{};
    RecitationRange? common;
    for (final (studentId: _, studentName: _, :recitation) in turns) {
      if (recitation.type != type) continue;
      final range = recitation.range;
      final count = counts[range] = (counts[range] ?? 0) + 1;
      if (common == null || count >= counts[common]!) common = range;
    }
    if (common != null) return common;
  }
  return null;
}
