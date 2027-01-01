import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/scheduling/data/schedule_api_client.dart';
import 'package:halaqaty_mobile/features/scheduling/presentation/schedule_pattern_text.dart';

/// 2026-10-05 is a Monday.
SchedulePlanInput _plan(Map<String, dynamic> repeat) =>
    SchedulePlanInput.fromJson({
      'anchor_local_date': '2026-10-05',
      'local_start_time': '18:00',
      'local_end_time': '19:00',
      'duration_minutes': 60,
      'timezone': 'Africa/Cairo',
      ...repeat,
    });

Map<String, dynamic> _weekly(int cadence, List<int> weekdays) => {
      'mode': 'weekday_pattern',
      'week_cadence': cadence,
      'weekdays': weekdays,
    };

Map<String, dynamic> _every(int count, String unit) =>
    {'mode': 'interval', 'interval_count': count, 'interval_unit': unit};

Map<String, dynamic> _on(List<String> dates) =>
    {'mode': 'selected_dates', 'selected_dates': dates};

void main() {
  final cases = <(Map<String, dynamic>, String, String)>[
    (
      _weekly(1, [0, 3, 1]),
      'Weekly: Monday, Wednesday, Sunday',
      'أسبوعي: الاثنين، الأربعاء، الأحد',
    ),
    (_weekly(2, [5]), 'Every two weeks: Friday', 'كل أسبوعين: الجمعة'),
    (_every(1, 'day'), 'Every day', 'كل يوم'),
    (_every(2, 'day'), 'Every 2 days', 'كل يومين'),
    (_every(3, 'day'), 'Every 3 days', 'كل 3 أيام'),
    (_every(1, 'week'), 'Every week: Monday', 'كل أسبوع: الاثنين'),
    (_every(12, 'week'), 'Every 12 weeks: Monday', 'كل 12 أسبوعًا: الاثنين'),
    (
      _on(['2026-10-12', '2026-10-05']),
      'Selected dates: October 5, October 12',
      'تواريخ محددة: 5 أكتوبر، 12 أكتوبر',
    ),
    (
      _on([for (var day = 11; day < 18; day++) '2026-10-$day']),
      'Selected dates: 7',
      'تواريخ محددة: 7',
    ),
    ({'mode': 'added_later'}, 'Unknown', 'غير معروف'),
  ];

  for (final (repeat, english, arabic) in cases) {
    test('says "$english" in both languages', () {
      expect(schedulePatternText(_plan(repeat), false), english);
      expect(schedulePatternText(_plan(repeat), true), arabic);
    });
  }
}
