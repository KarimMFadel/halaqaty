import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The earliest birth year the server accepts (ADR-037).
const _firstBirthYear = 1900;

/// Keeps digits only and turns Arabic-Indic (٠–٩) and Persian (۰–۹) digits
/// into 0–9, so a year typed on an Arabic keyboard is accepted.
final TextInputFormatter birthYearDigitsFormatter =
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

/// The message for an empty or impossible year, or null when [text] is a
/// year from 1900 to the current year. The age rule itself stays on the
/// server, which answers `ERR_BELOW_MINIMUM_AGE`.
String? birthYearError(String text, {required bool rtl, DateTime? now}) {
  final value = text.trim();
  if (value.isEmpty) {
    return rtl ? 'سنة الميلاد مطلوبة' : 'Year of birth is required';
  }
  final thisYear = (now ?? DateTime.now()).year;
  final year = int.tryParse(value);
  if (value.length != 4 ||
      year == null ||
      year < _firstBirthYear ||
      year > thisYear) {
    return rtl
        ? 'اكتب سنة من $_firstBirthYear إلى $thisYear'
        : 'Enter a year from $_firstBirthYear to $thisYear';
  }
  return null;
}

/// A four-digit year-of-birth field (OQ-069): a year is enough, no date.
class BirthYearField extends StatelessWidget {
  const BirthYearField({
    super.key,
    required this.controller,
    this.errorText,
  });

  final TextEditingController controller;

  /// A field error from the server.
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    return TextFormField(
      controller: controller,
      keyboardType: TextInputType.number,
      textInputAction: TextInputAction.next,
      inputFormatters: [
        birthYearDigitsFormatter,
        LengthLimitingTextInputFormatter(4),
      ],
      // Digits read left to right in both directions.
      textDirection: TextDirection.ltr,
      decoration: InputDecoration(
        labelText: isRtl ? 'سنة الميلاد' : 'Year of birth',
        hintText: isRtl ? 'مثل: 2005' : 'e.g. 2005',
        errorText: errorText,
      ),
      validator: (value) => birthYearError(value ?? '', rtl: isRtl),
    );
  }
}
