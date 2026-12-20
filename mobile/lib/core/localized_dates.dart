/// Month names shared by every screen that writes a date in words.
const _englishMonths = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

const _arabicMonths = [
  'يناير',
  'فبراير',
  'مارس',
  'أبريل',
  'مايو',
  'يونيو',
  'يوليو',
  'أغسطس',
  'سبتمبر',
  'أكتوبر',
  'نوفمبر',
  'ديسمبر',
];

const _englishWeekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

const _arabicWeekdays = [
  'الاثنين',
  'الثلاثاء',
  'الأربعاء',
  'الخميس',
  'الجمعة',
  'السبت',
  'الأحد',
];

/// Name of [weekday], numbered as in [DateTime.weekday].
String localizedWeekday(int weekday, bool rtl) =>
    (rtl ? _arabicWeekdays : _englishWeekdays)[weekday - 1];

/// Name of the 1-based [month] in Arabic when [rtl], otherwise in English.
String localizedMonthName(int month, bool rtl) =>
    (rtl ? _arabicMonths : _englishMonths)[month - 1];

/// Day and month of [date], such as `17 ديسمبر` or `December 17`.
String localizedDayMonth(DateTime date, bool rtl) {
  final month = localizedMonthName(date.month, rtl);
  return rtl ? '${date.day} $month' : '$month ${date.day}';
}

/// Day, month, and year of [date], such as `17 ديسمبر 2026`.
String localizedFullDate(DateTime date, bool rtl) =>
    '${localizedDayMonth(date, rtl)}${rtl ? '' : ','} ${date.year}';

/// 12-hour clock time of [date]. The parts stay on one line.
String localizedTime(DateTime date, bool rtl) {
  final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
  final minute = date.minute.toString().padLeft(2, '0');
  final half = date.hour < 12 ? (rtl ? 'ص' : 'AM') : (rtl ? 'م' : 'PM');
  return '$hour:$minute\u00A0$half';
}
