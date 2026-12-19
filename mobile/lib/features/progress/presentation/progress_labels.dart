import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/localized_dates.dart';
import 'package:halaqaty_mobile/features/attendance/data/attendance_api_client.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/attendance_screen.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_models.dart';
import 'package:halaqaty_mobile/features/scheduling/application/calendar_controller.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

/// Labels that place dates in the signed-in user's own timezone.
ProgressLabels watchMyProgressLabels(BuildContext context, WidgetRef ref) =>
    ProgressLabels(
      rtl: Directionality.of(context) == TextDirection.rtl,
      timezone: ref.watch(authControllerProvider
          .select((auth) => auth.user?.timezone ?? 'UTC')),
    );

/// Text and dates shared by the progress screens.
class ProgressLabels {
  const ProgressLabels({required this.rtl, required this.timezone});

  final bool rtl;

  /// IANA zone that places an instant on a calendar day.
  final String timezone;

  String text(String arabic, String english) => rtl ? arabic : english;

  /// Joins short facts. A middle dot beside Arabic numbers reads as a zero, so
  /// Arabic uses a comma.
  String facts(Iterable<String> parts) => parts.join(rtl ? '، ' : ' · ');

  /// Keeps a name written in the other script from reordering its neighbours.
  String name(String value) => '\u2068$value\u2069';

  String surah(String arabic, String transliterated) =>
      name(rtl ? arabic : transliterated);

  String ayahs(int from, int to) =>
      _inReadingOrder(from == to ? '$from' : '$from–$to');

  String ranges(List<AyahRange> ranges) => _inReadingOrder([
        for (final range in ranges) ayahs(range.from, range.to),
      ].join(rtl ? '، ' : ', '));

  String _inReadingOrder(String numbers) =>
      '${rtl ? '\u2067' : '\u2066'}$numbers\u2069';

  String recitationTitle(Recitation recitation) =>
      '${surah(recitation.surahNameArabic, recitation.surahNameTransliterated)}'
      ' ${ayahs(recitation.fromAyah, recitation.toAyah)}';

  String recitationFacts(Recitation recitation) => facts([
        SessionUiLabels.roundTypeLabel(recitation.type, rtl),
        name(recitation.circleName),
        date(recitation.completedAt),
      ]);

  String grade(String? grade) => grade == null
      ? text('لم تُقيّم بعد', 'Not graded yet')
      : SessionUiLabels.gradeLabel(grade, rtl);

  /// Day and month, with the year unless it is the current one.
  String date(DateTime instant, {bool withYear = false}) {
    final day = calendarTimeInZone(instant, timezone);
    final dayMonth = localizedDayMonth(day, rtl);
    final isThisYear =
        day.year == calendarTimeInZone(DateTime.now(), timezone).year;
    if (isThisYear && !withYear) return dayMonth;
    return '$dayMonth${rtl ? '' : ','} ${day.year}';
  }

  /// Whole coverage percent. Only complete coverage reads 100%, and only zero
  /// coverage reads 0%.
  String percent(double value) {
    if (value <= 0) return '0%';
    if (value >= 100) return '100%';
    return '${value.round().clamp(1, 99)}%';
  }

  String coverage(SurahProgress surah) {
    final remainder = surah.ayahCount % 100;
    final ayahWord = remainder >= 3 && remainder <= 10 ? 'آيات' : 'آية';
    return facts([
      text('${surah.coveredAyahs} من ${surah.ayahCount} $ayahWord',
          '${surah.coveredAyahs} of ${surah.ayahCount} Ayahs'),
      percent(surah.coveragePercent),
    ]);
  }

  String lastRevision(LastRevision revision) =>
      '${revision.isAssessment ? text('اعتُمد الحفظ', 'Approved') : text('آخر مراجعة', 'Last revised')}'
      ' ${_timeSince(revision.at)}';

  /// Counts full days, like the server's 30-day reminder.
  String _timeSince(DateTime instant) {
    final days = DateTime.now().difference(instant).inDays;
    if (days < 1) return text('منذ أقل من يوم', 'less than a day ago');
    final arabic = switch (days) {
      1 => 'يوم',
      2 => 'يومين',
      <= 10 => '$days أيام',
      _ => '$days يومًا',
    };
    return text('منذ $arabic', '$days day${days == 1 ? '' : 's'} ago');
  }

  ({IconData icon, String label}) attendance(AttendanceStatus? status) => (
        icon: switch (status) {
          AttendanceStatus.present => Icons.check,
          AttendanceStatus.late => Icons.schedule,
          AttendanceStatus.absent => Icons.close,
          AttendanceStatus.excused => Icons.event_busy_outlined,
          null => Icons.remove,
        },
        label: status == null
            ? text('غير مسجل', 'Not recorded')
            : attendanceStatusLabel(status, rtl),
      );

  ({IconData icon, String label}) surahStatus(SurahStatus status) =>
      switch (status) {
        SurahStatus.memorized => (
            icon: Icons.check_circle_outline,
            label: text('محفوظة', 'Memorized')
          ),
        SurahStatus.inRevision => (
            icon: Icons.sync,
            label: text('قيد المراجعة', 'In revision')
          ),
        SurahStatus.needsRecap => (
            icon: Icons.priority_high,
            label: text('تحتاج مراجعة', 'Needs recap')
          ),
        SurahStatus.inProgress => (
            icon: Icons.schedule,
            label: text('قيد الحفظ', 'In progress')
          ),
        SurahStatus.notStarted => (
            icon: Icons.radio_button_unchecked,
            label: text('لم تبدأ', 'Not started')
          ),
      };

  String outcome(AssessmentOutcome outcome) => switch (outcome) {
        AssessmentOutcome.memorized => text('محفوظة', 'Memorized'),
        AssessmentOutcome.needsRevision => text('تحتاج مراجعة', 'Needs recap'),
        AssessmentOutcome.deferred => text('مؤجل', 'Deferred'),
      };
}
