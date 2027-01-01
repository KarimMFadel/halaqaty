import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/core/deleted_user.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/core/localized_dates.dart';
import 'package:halaqaty_mobile/core/text/arabic_count.dart';
import 'package:halaqaty_mobile/features/attendance/data/attendance_api_client.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/attendance_screen.dart';
import 'package:halaqaty_mobile/features/progress/domain/next_assignment.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_models.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_statistics.dart';
import 'package:halaqaty_mobile/features/progress/domain/quran_divisions.dart';
import 'package:halaqaty_mobile/features/scheduling/application/calendar_controller.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

/// Labels that place dates in the signed-in user's own timezone.
ProgressLabels watchMyProgressLabels(BuildContext context, WidgetRef ref) =>
    ProgressLabels(
      rtl: Directionality.of(context) == TextDirection.rtl,
      timezone: ref.watch(viewerTimeZoneProvider),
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
  String name(String value) => isolatedName(value);

  /// A person's isolated name in the screen language, or the deleted-user
  /// label when it is null.
  String person(String? value) => value == null
      ? deletedUserName(rtl: rtl)
      : name(localizedPersonName(value, rtl: rtl));

  String surah(String arabic, String transliterated) =>
      name(rtl ? arabic : transliterated);

  String ayahs(int from, int to) => ayahNumbers(from, to, rtl: rtl);

  String ranges(List<AyahRange> ranges) => inReadingOrder(
      [
        for (final range in ranges) ayahs(range.from, range.to),
      ].join(rtl ? '، ' : ', '),
      rtl: rtl);

  /// A part has the name of the round it is recited in.
  String assignmentPart(AssignmentPart part) =>
      SessionUiLabels.roundTypeLabel(part.wire, rtl);

  String recitationTitle(Recitation recitation) => recitationRangeText(
        rtl: rtl,
        surah: text(
            recitation.surahNameArabic, recitation.surahNameTransliterated),
        fromAyah: recitation.fromAyah,
        endSurah: rtl
            ? recitation.toSurahNameArabic
            : recitation.toSurahNameTransliterated,
        toAyah: recitation.toAyah,
      );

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
    return localizedFullDate(day, rtl);
  }

  /// Weekday, day, and time of a session or a decision. The time stays on one
  /// line.
  String dateTime(DateTime instant) {
    final local = calendarTimeInZone(instant, timezone);
    final weekday = localizedWeekday(local.weekday, rtl);
    return '$weekday${text('', ',')} ${date(instant)}${text('،', ',')} '
        '${localizedTime(local, rtl)}';
  }

  String get tooManyRequests => text(
      'محاولات كثيرة. انتظر دقيقة ثم حاول مرة أخرى.',
      'Too many attempts. Wait a minute, then try again.');

  /// An inclusive range of calendar days, which have no timezone.
  String dayRange(DayRange days) {
    final (:from, :to) = days;
    final start = localizedDayMonth(from, rtl);
    final end = localizedDayMonth(to, rtl);
    final startYear = from.year == to.year ? '' : ' ${from.year}';
    return text('من $start$startYear إلى $end ${to.year}',
        '$start${startYear.isEmpty ? '' : ',$startYear'} to $end, ${to.year}');
  }

  String readOnlyUntil(DateTime accessUntil) {
    final day = date(accessUntil, withYear: true);
    return facts([
      text('للقراءة فقط', 'Read only'),
      text('السجلات حتى $day', 'records through $day'),
    ]);
  }

  /// A rate without sessions is missing, not zero.
  String rate(ProgressRate rate) => switch (rate.percent) {
        null => text('غير متاح', 'Not available'),
        final percent => this.percent(percent),
      };

  String rateSessions(ProgressRate rate) => text(
      '${rate.numerator} من ${sessions(rate.denominator)}',
      '${rate.numerator} of ${sessions(rate.denominator)}');

  String rateWithCounts(String name, ProgressRate rate) =>
      '$name: ${this.rate(rate)} (${text('${rate.numerator} من ${rate.denominator}', '${rate.numerator} of ${rate.denominator}')})';

  String sessions(int count) => text(
        switch (count) {
          1 => 'جلسة واحدة',
          2 => 'جلستين',
          _ =>
            '$count ${arabicCounted(count, few: 'جلسات', many: 'جلسة', other: 'جلسة')}',
        },
        '$count session${count == 1 ? '' : 's'}',
      );

  /// Whole percent. Only a complete value reads 100%, and only zero reads 0%.
  String percent(double value) {
    if (value <= 0) return '0%';
    if (value >= 100) return '100%';
    return '${value.round().clamp(1, 99)}%';
  }

  String coverage({
    required int covered,
    required int total,
    required double percent,
  }) {
    final ayahWord =
        arabicCounted(total, few: 'آيات', many: 'آية', other: 'آية');
    return facts([
      text('$covered من $total $ayahWord', '$covered of $total Ayahs'),
      this.percent(percent),
    ]);
  }

  String divisionLevel(DivisionLevel level) => switch (level) {
        DivisionLevel.juz => text('جزء', 'Juz'),
        DivisionLevel.hizb => text('حزب', 'Hizb'),
        DivisionLevel.rub => text('ربع', "Rub'"),
      };

  /// A division's number, and its Arabic name in both languages if it has one.
  String division(DivisionLevel level, int number, String? nameArabic) =>
      facts([
        '${divisionLevel(level)} $number',
        if (nameArabic != null) name(nameArabic),
      ]);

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
      _ =>
        '$days ${arabicCounted(days, few: 'أيام', many: 'يومًا', other: 'يوم')}',
    };
    return text('منذ $arabic', '$days day${days == 1 ? '' : 's'} ago');
  }

  ({IconData icon, String label}) attendance(SessionHistoryItem session) {
    final status = session.attendanceStatus;
    if (status == null) {
      return session.isAttendanceRecorded
          ? _unknownStatus
          : attendanceNotRecorded;
    }
    return attendanceStatus(status);
  }

  /// For a session held before attendance was recorded.
  ({IconData icon, String label}) get attendanceNotRecorded =>
      (icon: Icons.remove, label: text('غير مسجل', 'Not recorded'));

  ({IconData icon, String label}) attendanceStatus(AttendanceStatus status) => (
        icon: switch (status) {
          AttendanceStatus.present => Icons.check,
          AttendanceStatus.late => Icons.schedule,
          AttendanceStatus.absent => Icons.close,
          AttendanceStatus.excused => Icons.event_busy_outlined,
          AttendanceStatus.unknown => Icons.help_outline,
        },
        label: attendanceStatusLabel(status, rtl),
      );

  /// For a status that only a newer app version can name.
  ({IconData icon, String label}) get _unknownStatus => (
        icon: Icons.help_outline,
        label: text('حالة غير معروفة', 'Unknown status')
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
        SurahStatus.unknown => _unknownStatus,
      };

  String outcome(AssessmentOutcome outcome) => switch (outcome) {
        AssessmentOutcome.memorized => text('محفوظة', 'Memorized'),
        AssessmentOutcome.needsRevision => text('تحتاج مراجعة', 'Needs recap'),
        AssessmentOutcome.deferred => text('مؤجل', 'Deferred'),
        AssessmentOutcome.unknown => text('قرار غير معروف', 'Unknown decision'),
      };
}
