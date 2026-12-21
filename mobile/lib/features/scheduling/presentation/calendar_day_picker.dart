import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/core/localized_dates.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/floating_menu_field.dart';

const _cellSize = 48.0;

/// The week starts on Saturday in both languages.
const _weekdays = [
  DateTime.saturday,
  DateTime.sunday,
  DateTime.monday,
  DateTime.tuesday,
  DateTime.wednesday,
  DateTime.thursday,
  DateTime.friday,
];

const _arabicInitials = ['س', 'ح', 'ن', 'ث', 'ر', 'خ', 'ج'];
const _englishInitials = ['Sa', 'Su', 'Mo', 'Tu', 'We', 'Th', 'Fr'];

/// A month grid that marks the days with sessions. Where its days would be too
/// small to tap, a small menu of those days replaces it.
class CalendarDayPicker extends StatelessWidget {
  const CalendarDayPicker({
    super.key,
    required this.month,
    required this.today,
    required this.sessionCounts,
    required this.selectedDay,
    required this.onSelected,
  });

  final DateTime month;
  final DateTime today;

  /// Sessions by day of the month, only for days that have some.
  final Map<int, int> sessionCounts;
  final int? selectedDay;

  /// Receives null for the whole month.
  final ValueChanged<int?> onSelected;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return LayoutBuilder(builder: (context, constraints) {
      if (usesLargeText(context) ||
          constraints.maxWidth < _cellSize * _weekdays.length) {
        return sessionCounts.isEmpty ? const SizedBox.shrink() : _menu(rtl);
      }
      return _grid(context, rtl);
    });
  }

  String _dayLabel(int day, bool rtl) =>
      localizedDayMonth(DateTime(month.year, month.month, day), rtl);

  Widget _menu(bool rtl) {
    final days = sessionCounts.keys.toList()..sort();
    final wholeMonth = rtl ? 'كل الشهر' : 'Whole month';
    final selected = selectedDay;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: FloatingMenuField(
        key: const Key('calendarDayMenu'),
        label: rtl ? 'اليوم' : 'Day',
        value: selected == null ? wholeMonth : _dayLabel(selected, rtl),
        itemCount: days.length + 1,
        selectedIndex: selected == null ? 0 : days.indexOf(selected) + 1,
        choiceAt: (index) => index == 0
            ? (
                title: wholeMonth,
                detail: _sessionCount(
                    sessionCounts.values.reduce((a, b) => a + b), rtl),
              )
            : (
                title: _dayLabel(days[index - 1], rtl),
                detail: _sessionCount(sessionCounts[days[index - 1]]!, rtl),
              ),
        onSelected: (index) => onSelected(index == 0 ? null : days[index - 1]),
      ),
    );
  }

  Widget _grid(BuildContext context, bool rtl) {
    final theme = Theme.of(context);
    final initials = rtl ? _arabicInitials : _englishInitials;
    final emptyCells =
        (DateTime(month.year, month.month).weekday - _weekdays.first) %
            _weekdays.length;
    final lastDay = DateTime(month.year, month.month + 1, 0).day;
    return Column(
      key: const Key('calendarGrid'),
      children: [
        Row(
          children: [
            for (final (index, weekday) in _weekdays.indexed)
              Expanded(
                child: Semantics(
                  container: true,
                  label: localizedWeekday(weekday, rtl),
                  excludeSemantics: true,
                  child: Text(
                    initials[index],
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ),
              ),
          ],
        ),
        for (var first = 1 - emptyCells;
            first <= lastDay;
            first += _weekdays.length)
          Row(
            children: [
              for (var day = first; day < first + _weekdays.length; day++)
                Expanded(
                  child: day < 1 || day > lastDay
                      ? const SizedBox.shrink()
                      : _day(context, day, rtl),
                ),
            ],
          ),
      ],
    );
  }

  Widget _day(BuildContext context, int day, bool rtl) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final count = sessionCounts[day];
    final isSelected = day == selectedDay;
    final isToday = today.year == month.year &&
        today.month == month.month &&
        today.day == day;
    final onTap = count == null ? null : () => onSelected(day);
    final color = isSelected ? scheme.onPrimary : scheme.onSurface;
    return Semantics(
      key: Key('calendarDay-$day'),
      container: true,
      button: count != null,
      selected: isSelected,
      label: [
        _dayLabel(day, rtl),
        if (isToday) rtl ? 'اليوم' : 'today',
        if (count != null) _sessionCount(count, rtl),
      ].join(rtl ? '، ' : ', '),
      onTap: onTap,
      excludeSemantics: true,
      child: Center(
        child: SizedBox.square(
          dimension: _cellSize,
          child: Material(
            color: isSelected ? scheme.primary : Colors.transparent,
            shape: CircleBorder(
              side: isToday
                  ? BorderSide(color: scheme.primary, width: 2)
                  : BorderSide.none,
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text('$day',
                      style:
                          theme.textTheme.bodyMedium?.copyWith(color: color)),
                  // Every day keeps this space, so the numbers stay level.
                  Container(
                    width: 6,
                    height: 6,
                    decoration: count == null
                        ? null
                        : BoxDecoration(
                            shape: BoxShape.circle,
                            color:
                                isSelected ? scheme.onPrimary : scheme.primary,
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String _sessionCount(int count, bool rtl) {
  if (!rtl) return count == 1 ? '1 session' : '$count sessions';
  return switch (count) {
    1 => 'جلسة واحدة',
    2 => 'جلستان',
    <= 10 => '$count جلسات',
    _ => '$count جلسة',
  };
}
