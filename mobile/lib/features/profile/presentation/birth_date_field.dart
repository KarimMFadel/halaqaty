import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The earliest birth year the server accepts (ADR-040).
const _firstBirthYear = 1900;

/// Halaqaty is for people aged 13 and over for now (OQ-069).
const _minimumAge = 13;

/// Keeps digits only and turns Arabic-Indic (٠–٩) and Persian (۰–۹) digits
/// into 0–9, so a date typed on an Arabic keyboard is accepted.
final TextInputFormatter birthDateDigitsFormatter =
    TextInputFormatter.withFunction((oldValue, newValue) {
  final digits = StringBuffer();
  for (final rune in newValue.text.runes) {
    if (rune >= 0x30 && rune <= 0x39) {
      digits.writeCharCode(rune);
    } else if (rune >= 0x660 && rune <= 0x669) {
      digits.writeCharCode(rune - 0x660 + 0x30);
    } else if (rune >= 0x6F0 && rune <= 0x6F9) {
      digits.writeCharCode(rune - 0x6F0 + 0x30);
    }
  }
  final text = digits.toString();
  return TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: text.length),
  );
});

/// The three parts of a date of birth as typed: day, month and year.
class BirthDateInput {
  final day = TextEditingController();
  final month = TextEditingController();
  final year = TextEditingController();

  bool get isEmpty =>
      day.text.trim().isEmpty &&
      month.text.trim().isEmpty &&
      year.text.trim().isEmpty;

  /// The typed date, or null when it is not a real calendar date.
  DateTime? get date =>
      parseBirthDate(day: day.text, month: month.text, year: year.text);

  void dispose() {
    day.dispose();
    month.dispose();
    year.dispose();
  }
}

/// The date for [day], [month] and [year], or null when they do not make a
/// real calendar date (such as 30 February).
DateTime? parseBirthDate({
  required String day,
  required String month,
  required String year,
}) {
  final d = int.tryParse(day.trim());
  final m = int.tryParse(month.trim());
  final y = int.tryParse(year.trim());
  if (d == null || m == null || y == null || year.trim().length != 4) {
    return null;
  }
  final date = DateTime.utc(y, m, d);
  if (date.year != y || date.month != m || date.day != d) return null;
  return date;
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

/// The message for a missing or impossible date of birth, or null when it is
/// a real date from 1900 to today. An empty date is accepted when it is not
/// [required]. Being under 13 is not an error here: the screen says it gently.
String? birthDateError(
  BirthDateInput input, {
  required bool rtl,
  required bool required,
  DateTime? now,
}) {
  if (input.isEmpty) {
    if (!required) return null;
    return rtl ? 'تاريخ الميلاد مطلوب' : 'Date of birth is required';
  }
  final date = input.date;
  if (date == null ||
      date.year < _firstBirthYear ||
      date.isAfter(_utcToday(now))) {
    return rtl
        ? 'اكتب تاريخًا صحيحًا من سنة $_firstBirthYear حتى اليوم'
        : 'Enter a real date from $_firstBirthYear to today';
  }
  return null;
}

/// The date of birth as three small fields, day, month and year (OQ-069).
/// The server checks the age to the day and keeps only the year, so a saved
/// account sees its year and may leave the date empty.
class BirthDateField extends StatelessWidget {
  const BirthDateField({
    super.key,
    required this.input,
    required this.savedYear,
    this.errorText,
  });

  final BirthDateInput input;

  /// The year already stored; null until the first completion, when the date
  /// is required.
  final int? savedYear;

  /// A field error from the server.
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final theme = Theme.of(context);
    return FormField<void>(
      validator: (_) =>
          birthDateError(input, rtl: isRtl, required: savedYear == null),
      builder: (field) {
        final error = field.errorText ?? errorText;
        final help = savedYear == null
            ? null
            : isRtl
                ? 'سنة الميلاد المحفوظة $savedYear. اترك التاريخ فارغًا لتبقى كما هي.'
                : 'Saved year of birth: $savedYear. Leave the date empty to keep it.';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // In Arabic the day comes first on the right.
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _part(
                    key: const Key('profileBirthDayField'),
                    controller: input.day,
                    label: isRtl ? 'يوم الميلاد' : 'Birth day',
                    hint: isRtl ? 'مثل: 15' : 'e.g. 15',
                    maxLength: 2,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _part(
                    key: const Key('profileBirthMonthField'),
                    controller: input.month,
                    label: isRtl ? 'شهر الميلاد' : 'Birth month',
                    hint: isRtl ? 'مثل: 4' : 'e.g. 4',
                    maxLength: 2,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: _part(
                    key: const Key('profileBirthYearField'),
                    controller: input.year,
                    label: isRtl ? 'سنة الميلاد' : 'Year of birth',
                    hint: isRtl ? 'مثل: 2005' : 'e.g. 2005',
                    maxLength: 4,
                  ),
                ),
              ],
            ),
            if (error != null || help != null)
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(12, 4, 12, 0),
                child: Text(
                  error ?? help!,
                  key: const Key('profileBirthDateMessage'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: error != null
                        ? theme.colorScheme.error
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _part({
    required Key key,
    required TextEditingController controller,
    required String label,
    required String hint,
    required int maxLength,
  }) {
    return KeyedSubtree(
      key: key,
      child: TextField(
        controller: controller,
        keyboardType: TextInputType.number,
        textInputAction: TextInputAction.next,
        inputFormatters: [
          birthDateDigitsFormatter,
          LengthLimitingTextInputFormatter(maxLength),
        ],
        // Digits read left to right in both directions.
        textDirection: TextDirection.ltr,
        decoration: InputDecoration(labelText: label, hintText: hint),
      ),
    );
  }
}
