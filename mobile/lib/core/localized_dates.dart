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

/// Name of the 1-based [month] in Arabic when [rtl], otherwise in English.
String localizedMonthName(int month, bool rtl) =>
    (rtl ? _arabicMonths : _englishMonths)[month - 1];

/// Day and month of [date], such as `17 ديسمبر` or `December 17`.
String localizedDayMonth(DateTime date, bool rtl) {
  final month = localizedMonthName(date.month, rtl);
  return rtl ? '${date.day} $month' : '$month ${date.day}';
}
