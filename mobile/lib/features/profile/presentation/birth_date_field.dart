import 'dart:math';

import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/core/localized_dates.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/floating_menu_field.dart';

/// The earliest birth year the server accepts (ADR-040).
const _firstBirthYear = 1900;

/// Halaqaty is for people aged 13 and over for now (OQ-069).
const _minimumAge = 13;

/// The year list opens this many years back, near most people's year and
/// without pointing at the minimum age.
const _openingAge = 20;

/// The chosen parts of a date of birth, each null until it is chosen.
@immutable
class BirthDateParts {
  const BirthDateParts({this.day, this.month, this.year, this.lostDay});

  final int? day;
  final int? month;
  final int? year;

  /// The day that was cleared because the chosen month does not have it.
  final int? lostDay;

  bool get isEmpty => day == null && month == null && year == null;

  /// How many days the chosen month has. February has 29 until a year says
  /// otherwise.
  int get dayCount =>
      month == null ? 31 : DateTime.utc(year ?? 2000, month! + 1, 0).day;

  /// The chosen date, or null until all three parts are chosen.
  DateTime? get date => day == null || month == null || year == null
      ? null
      : DateTime.utc(year!, month!, day!);

  BirthDateParts withDay(int day) =>
      BirthDateParts(day: day, month: month, year: year);

  BirthDateParts withMonth(int month) => _fitted(month, year);

  BirthDateParts withYear(int year) => _fitted(month, year);

  /// Clears a day that [month] of [year] does not have, never moving it to
  /// another day. A cleared day stays cleared until the person chooses again.
  BirthDateParts _fitted(int? month, int? year) {
    final dayCount = BirthDateParts(month: month, year: year).dayCount;
    bool isMissing(int? day) => day != null && day > dayCount;
    return BirthDateParts(
      day: isMissing(day) ? null : day,
      month: month,
      year: year,
      lostDay: [day, lostDay].where(isMissing).firstOrNull,
    );
  }
}

/// The date as the server reads it: `YYYY-MM-DD`.
String birthDateToIso(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

/// Today's UTC date, the day the server checks the age on.
DateTime _utcToday(DateTime? now) {
  final utc = (now ?? DateTime.now()).toUtc();
  return DateTime.utc(utc.year, utc.month, utc.day);
}

/// Whether the person born on [born] has not yet completed 13 years on the
/// current UTC day, the server's rule (ADR-040). A 29 February birthday is
/// reached on 1 March in years without it. The server stays authoritative.
bool isBelowMinimumAge(DateTime born, {DateTime? now}) {
  // DateTime.utc moves 29 February to 1 March in a year without it.
  final thirteenth =
      DateTime.utc(born.year + _minimumAge, born.month, born.day);
  return _utcToday(now).isBefore(thirteenth);
}

/// The message for a missing, partial or future date of birth, or null. An
/// empty date is accepted when it is not [required]. Being under 13 is not an
/// error here: the screen says it gently.
String? birthDateError(
  BirthDateParts parts, {
  required bool rtl,
  required bool required,
  DateTime? now,
}) {
  if (parts.isEmpty) {
    if (!required) return null;
    return rtl ? 'تاريخ الميلاد مطلوب' : 'Date of birth is required';
  }
  final date = parts.date;
  if (date == null) {
    return rtl ? 'اختر اليوم والشهر والسنة' : 'Choose the day, month and year';
  }
  if (date.isAfter(_utcToday(now))) {
    return rtl ? 'اختر تاريخًا حتى اليوم' : 'Choose a date up to today';
  }
  return null;
}

/// The date of birth as three lists, day, month and year (OQ-069).
///
/// The server checks the age to the day and keeps only the year, so a saved
/// account sees its year and may leave the date empty. Years under 13 are
/// offered like any other, so nobody learns to give a false one.
class BirthDateField extends StatelessWidget {
  const BirthDateField({
    super.key,
    required this.parts,
    required this.onChanged,
    required this.savedYear,
    this.errorText,
  });

  final BirthDateParts parts;
  final ValueChanged<BirthDateParts> onChanged;

  /// The year already stored; null until the first completion, when the date
  /// is required.
  final int? savedYear;

  /// A field error from the server.
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return FormField<BirthDateParts>(
      autovalidateMode: AutovalidateMode.onUserInteractionIfError,
      validator: (_) =>
          birthDateError(parts, rtl: rtl, required: savedYear == null),
      builder: (field) {
        final error = _lostDayText(rtl) ?? field.errorText ?? errorText;
        void change(BirthDateParts next) {
          onChanged(next);
          field.didChange(next);
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              rtl ? 'تاريخ الميلاد' : 'Date of birth',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            _BirthDateLists(
              parts: parts,
              savedYear: savedYear,
              hasError: error != null,
              onChanged: change,
            ),
            if (error != null)
              MenuFieldMessage(error)
            else if (savedYear != null)
              MenuFieldMessage(
                rtl
                    ? 'سنة الميلاد المحفوظة $savedYear. اترك التاريخ فارغًا لتبقى كما هي.'
                    : 'Saved year of birth: $savedYear. Leave the date empty to keep it.',
                isError: false,
              ),
            if (savedYear != null && !parts.isEmpty)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  key: const Key('profileBirthDateClear'),
                  onPressed: () => change(const BirthDateParts()),
                  child: Text(rtl ? 'مسح التاريخ' : 'Clear the date'),
                ),
              ),
          ],
        );
      },
    );
  }

  String? _lostDayText(bool rtl) {
    final BirthDateParts(:lostDay, :month, :year) = parts;
    if (lostDay == null || month == null) return null;
    final name = localizedMonthName(month, rtl);
    // Only February changes with the year.
    final when =
        month == DateTime.february && year != null ? '$name $year' : name;
    return rtl
        ? 'لا يوجد يوم $lostDay في $when. اختر اليوم من جديد.'
        : '$when has no day $lostDay. Choose the day again.';
  }
}

const _gap = 6.0;

/// The widest text of each closed list at the default text size: "اليوم",
/// "أغسطس", and "2000", or "Month" where English months are shortened.
const _dayText = 26.0;
const _yearText = 42.0;
const _arabicMonthText = 66.0;
const _englishMonthText = 93.0;
const _shortEnglishMonthText = 42.0;

/// How the three closed lists share their row.
typedef _RowFit = ({double monthText, double textScale});

/// The three lists, always side by side.
///
/// Where the row is too narrow for the person's text size, the closed lists
/// shorten English month names, then shrink their text. The open lists do
/// neither.
class _BirthDateLists extends StatelessWidget {
  const _BirthDateLists({
    required this.parts,
    required this.savedYear,
    required this.hasError,
    required this.onChanged,
  });

  final BirthDateParts parts;
  final int? savedYear;
  final bool hasError;
  final ValueChanged<BirthDateParts> onChanged;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final textRoom =
          constraints.maxWidth - 2 * _gap - 3 * FloatingMenuField.rowChrome;
      final fit = _fit(context, textRoom);
      final textWidth = _dayText + fit.monthText + _yearText;
      Widget sized(double text, Widget list) => SizedBox(
            width: FloatingMenuField.rowChrome + textRoom * text / textWidth,
            child: list,
          );
      // In Arabic the day comes first on the right.
      return Row(
        spacing: _gap,
        children: [
          sized(_dayText, _day(context, fit)),
          sized(fit.monthText, _month(context, fit)),
          sized(_yearText, _year(context, fit)),
        ],
      );
    });
  }

  _RowFit _fit(BuildContext context, double textRoom) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final wanted = _textScale(context);
    double roomFor(double monthText) =>
        textRoom / (_dayText + monthText + _yearText);
    final fullMonth = rtl ? _arabicMonthText : _englishMonthText;
    final monthText = rtl || roomFor(fullMonth) >= wanted
        ? fullMonth
        : _shortEnglishMonthText;
    return (
      monthText: monthText,
      textScale: min(wanted, roomFor(monthText)),
    );
  }

  /// The person's text size, measured on the lists' own font size.
  static double _textScale(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(16) / 16;

  Widget _day(BuildContext context, _RowFit fit) => _list(
        context,
        fit: fit,
        menuText: _dayText,
        key: const Key('profileBirthDayField'),
        label: (ar: 'اليوم', en: 'Day'),
        chosen: parts.day,
        choices: [for (var day = 1; day <= parts.dayCount; day++) day],
        onChosen: (day) => onChanged(parts.withDay(day)),
      );

  Widget _month(BuildContext context, _RowFit fit) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final isShort = fit.monthText == _shortEnglishMonthText;
    return _list(
      context,
      fit: fit,
      menuText: _englishMonthText,
      key: const Key('profileBirthMonthField'),
      label: (ar: 'الشهر', en: 'Month'),
      chosen: parts.month,
      choices: [for (var month = 1; month <= 12; month++) month],
      nameOf: (month) => localizedMonthName(month, rtl),
      closedNameOf: isShort
          ? (month) => localizedMonthName(month, rtl).substring(0, 3)
          : null,
      onChosen: (month) => onChanged(parts.withMonth(month)),
    );
  }

  Widget _year(BuildContext context, _RowFit fit) {
    final thisYear = _utcToday(null).year;
    return _list(
      context,
      fit: fit,
      menuText: _yearText,
      key: const Key('profileBirthYearField'),
      label: (ar: 'السنة', en: 'Year'),
      chosen: parts.year,
      choices: [
        for (var year = thisYear; year >= _firstBirthYear; year--) year,
      ],
      initialIndex: savedYear == null ? _openingAge : thisYear - savedYear!,
      onChosen: (year) => onChanged(parts.withYear(year)),
    );
  }

  Widget _list(
    BuildContext context, {
    required _RowFit fit,
    required double menuText,
    required Key key,
    required ({String ar, String en}) label,
    required int? chosen,
    required List<int> choices,
    required ValueChanged<int> onChosen,
    String Function(int choice) nameOf = _digits,
    String Function(int choice)? closedNameOf,
    int initialIndex = 0,
  }) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return FloatingMenuField(
      key: key,
      label: rtl ? label.ar : label.en,
      value: chosen == null ? '—' : (closedNameOf ?? nameOf)(chosen),
      semanticValue: chosen != null
          ? nameOf(chosen)
          : (rtl ? 'لم يُختر بعد' : 'Not chosen'),
      // A complete date can only be wrong as a whole.
      hasError: hasError && (chosen == null || parts.date != null),
      rowTextScaler: TextScaler.linear(fit.textScale),
      // The rows' padding and the scroll bar sit beside the text.
      minMenuWidth: menuText * _textScale(context) + 32,
      itemCount: choices.length,
      selectedIndex: chosen == null ? null : choices.indexOf(chosen),
      initialIndex: initialIndex,
      choiceAt: (index) => (title: nameOf(choices[index]), detail: null),
      onSelected: (index) => onChosen(choices[index]),
    );
  }

  static String _digits(int number) => '$number';
}
