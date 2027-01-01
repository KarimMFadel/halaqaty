import 'package:halaqaty_mobile/core/localized_dates.dart';
import 'package:halaqaty_mobile/core/server_value.dart';
import 'package:halaqaty_mobile/core/text/arabic_count.dart';
import 'package:halaqaty_mobile/features/scheduling/data/schedule_api_client.dart';

/// More dates than this are counted, not listed, to keep the card short.
const _maxListedDates = 6;

/// The days on which [plan] repeats, in words: `Weekly: Monday, Wednesday`.
String schedulePatternText(SchedulePlanInput plan, bool rtl) {
  if (!plan.isKnownRepeat) return unknownValueLabel(rtl);
  final separator = rtl ? '، ' : ', ';
  switch (plan.mode) {
    case ScheduleModes.weekdayPattern:
      final days = [...?plan.weekdays]..sort(
          (a, b) => _isoWeekday(a).compareTo(_isoWeekday(b)),
        );
      final names =
          days.map((day) => localizedWeekday(_isoWeekday(day), rtl)).join(
                separator,
              );
      final cadence = plan.weekCadence == 2
          ? (rtl ? 'كل أسبوعين' : 'Every two weeks')
          : (rtl ? 'أسبوعي' : 'Weekly');
      return '$cadence: $names';
    case ScheduleModes.interval:
      final count = plan.intervalCount ?? 1;
      if (plan.intervalUnit != 'week') return _everyDays(count, rtl);
      final weekday = DateTime.parse(plan.anchorLocalDate).weekday;
      return '${_everyWeeks(count, rtl)}: ${localizedWeekday(weekday, rtl)}';
    default:
      final dates = [...?plan.selectedDates]..sort();
      final shown = dates.length > _maxListedDates
          ? '${dates.length}'
          : dates
              .map((date) => localizedDayMonth(DateTime.parse(date), rtl))
              .join(separator);
      return '${rtl ? 'تواريخ محددة' : 'Selected dates'}: $shown';
  }
}

/// The contract counts weekdays from Sunday as 0; [DateTime] has it as 7.
int _isoWeekday(int day) => day == 0 ? DateTime.sunday : day;

String _everyDays(int count, bool rtl) {
  if (!rtl) return count == 1 ? 'Every day' : 'Every $count days';
  return switch (count) {
    1 => 'كل يوم',
    2 => 'كل يومين',
    _ =>
      'كل $count ${arabicCounted(count, few: 'أيام', many: 'يومًا', other: 'يوم')}',
  };
}

String _everyWeeks(int count, bool rtl) {
  if (!rtl) return count == 1 ? 'Every week' : 'Every $count weeks';
  return switch (count) {
    1 => 'كل أسبوع',
    2 => 'كل أسبوعين',
    _ =>
      'كل $count ${arabicCounted(count, few: 'أسابيع', many: 'أسبوعًا', other: 'أسبوع')}',
  };
}
