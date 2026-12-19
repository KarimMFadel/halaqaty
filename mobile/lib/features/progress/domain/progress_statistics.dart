/// An inclusive range of calendar days, held as UTC midnights.
typedef DayRange = ({DateTime from, DateTime to});

/// The full Saturday-to-Friday week before the one that holds [lastDay].
DayRange lastWeekBefore(DateTime lastDay) {
  final sinceSaturday = (lastDay.weekday + 1) % 7;
  final thisWeek = lastDay.subtract(Duration(days: sinceSaturday));
  return (
    from: thisWeek.subtract(const Duration(days: 7)),
    to: thisWeek.subtract(const Duration(days: 1)),
  );
}

/// The month that holds [lastDay], up to that day.
DayRange monthThrough(DateTime lastDay) =>
    (from: DateTime.utc(lastDay.year, lastDay.month), to: lastDay);

DateTime parseDay(String day) => DateTime.parse('${day}T00:00:00Z');

String formatDay(DateTime day) => day.toIso8601String().substring(0, 10);

/// A rate with the counts behind it, as the server calculated them.
class ProgressRate {
  const ProgressRate({
    required this.numerator,
    required this.denominator,
    this.percent,
  });

  final int numerator;
  final int denominator;

  /// Null when no session counts towards the rate, which is not zero.
  final double? percent;

  factory ProgressRate.fromJson(Map<String, dynamic> json) => ProgressRate(
        numerator: json['numerator'] as int,
        denominator: json['denominator'] as int,
        percent: (json['percent'] as num?)?.toDouble(),
      );
}

/// Attendance and recitation totals of one period.
class ProgressStatistics {
  const ProgressStatistics({
    required this.days,
    required this.attendance,
    required this.practice,
    required this.present,
    required this.late,
    required this.absent,
    required this.excusedWithRecitation,
    required this.excusedWithoutRecitation,
    required this.recitedAyahs,
  });

  /// Calendar days in the student's timezone.
  final DayRange days;
  final ProgressRate attendance;
  final ProgressRate practice;
  final int present;
  final int late;
  final int absent;
  final int excusedWithRecitation;

  /// Left out of both rates.
  final int excusedWithoutRecitation;

  /// Includes repeats, unlike coverage.
  final int recitedAyahs;

  factory ProgressStatistics.fromJson(Map<String, dynamic> json) {
    final totals = json['totals'] as Map<String, dynamic>;
    final counts = totals['attendance_counts'] as Map<String, dynamic>;
    return ProgressStatistics(
      days: (
        from: parseDay(json['from_date'] as String),
        to: parseDay(json['to_date'] as String),
      ),
      attendance:
          ProgressRate.fromJson(totals['attendance'] as Map<String, dynamic>),
      practice:
          ProgressRate.fromJson(totals['practice'] as Map<String, dynamic>),
      present: counts['present'] as int,
      late: counts['late'] as int,
      absent: counts['absent'] as int,
      excusedWithRecitation: counts['excused_with_recitation'] as int,
      excusedWithoutRecitation: counts['excused_without_recitation'] as int,
      recitedAyahs: totals['recited_ayahs'] as int,
    );
  }
}

/// The two periods the Statistics tab compares.
typedef StatisticsPeriods = ({
  ProgressStatistics lastWeek,
  ProgressStatistics thisMonth,
});
