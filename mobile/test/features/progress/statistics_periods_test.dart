import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_statistics.dart';

void main() {
  DateTime day(int year, int month, int day) => DateTime.utc(year, month, day);

  for (final (lastDay, week, month) in [
    // Saturday opens a week, so the one before it has just ended.
    (
      day(2026, 12, 19),
      (from: day(2026, 12, 12), to: day(2026, 12, 18)),
      (from: day(2026, 12, 1), to: day(2026, 12, 19)),
    ),
    // Friday still belongs to the running week.
    (
      day(2026, 12, 18),
      (from: day(2026, 12, 5), to: day(2026, 12, 11)),
      (from: day(2026, 12, 1), to: day(2026, 12, 18)),
    ),
    (
      day(2027, 1, 1),
      (from: day(2026, 12, 19), to: day(2026, 12, 25)),
      (from: day(2027, 1, 1), to: day(2027, 1, 1)),
    ),
  ]) {
    test('periods up to $lastDay', () {
      expect(lastWeekBefore(lastDay), week);
      expect(monthThrough(lastDay), month);
    });
  }
}
