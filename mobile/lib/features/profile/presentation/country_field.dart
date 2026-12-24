import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/core/country_names.dart';
import 'package:halaqaty_mobile/features/progress/domain/surah_search.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/floating_menu_field.dart';

/// Other names people search for. Only the CLDR names are ever shown.
const _otherNames = {
  'AE': ['UAE'],
  'CI': ['Ivory Coast'],
  'CZ': ['Czech Republic'],
  'DK': ['الدنمارك'],
  'GB': ['UK', 'England', 'Great Britain', 'بريطانيا', 'إنجلترا'],
  'HU': ['المجر'],
  'NL': ['Holland'],
  'PS': ['Palestinian Territories', 'الأراضي الفلسطينية'],
  'SA': ['KSA'],
  'SY': ['سورية'],
  'TR': ['Turkey'],
  'US': [
    'USA',
    'United States of America',
    'الولايات المتحدة الأمريكية',
    'أمريكا'
  ],
};

final _arabicOrder = _sortedCodes((names) => names.ar);
final _englishOrder = _sortedCodes((names) => names.en);

List<String> _sortedCodes(String Function(CountryNames) nameOf) {
  final keys = {
    for (final MapEntry(key: code, value: names) in countryNames.entries)
      code: nameKey(nameOf(names)),
  };
  return keys.keys.toList()..sort((a, b) => keys[a]!.compareTo(keys[b]!));
}

/// Chooses a country by name, in the app's language, from a searchable menu.
///
/// The person sees names only; [code] is the ISO 3166-1 alpha-2 code that is
/// stored and sent.
class CountryField extends StatelessWidget {
  const CountryField({
    super.key,
    required this.code,
    required this.onChanged,
    this.errorText,
  });

  /// Null until a country is chosen. A saved code outside the list is kept
  /// until the person chooses another country.
  final String? code;
  final ValueChanged<String> onChanged;

  /// A field error from the server.
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final codes = rtl ? _arabicOrder : _englishOrder;
    final selected = code == null ? -1 : codes.indexOf(code!);
    return FormField<String>(
      autovalidateMode: AutovalidateMode.onUserInteractionIfError,
      validator: (_) => code != null
          ? null
          : rtl
              ? 'الدولة مطلوبة'
              : 'Country is required',
      builder: (field) {
        final error = field.errorText ?? errorText;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FloatingMenuField(
              label: rtl ? 'الدولة' : 'Country',
              value: _valueText(rtl),
              hasError: error != null,
              itemCount: codes.length,
              selectedIndex: selected < 0 ? null : selected,
              choiceAt: (index) =>
                  (title: _name(codes[index], rtl)!, detail: null),
              onSelected: (index) {
                onChanged(codes[index]);
                field.didChange(codes[index]);
              },
              searchLabel: rtl ? 'ابحث عن دولة' : 'Search for a country',
              matches: (query, index) => _matches(query, codes[index]),
            ),
            if (error != null) MenuFieldMessage(error),
          ],
        );
      },
    );
  }

  String _valueText(bool rtl) => switch (code) {
        null => rtl ? 'اختر من القائمة' : 'Choose from the list',
        final code => _name(code, rtl) ??
            (rtl
                ? 'دولة محفوظة ليست في القائمة'
                : 'Saved country, not in the list'),
      };

  static String? _name(String code, bool rtl) {
    final names = countryNames[code];
    return rtl ? names?.ar : names?.en;
  }

  /// Finds either language's name, whichever one the app is showing.
  static bool _matches(String query, String code) {
    final names = countryNames[code]!;
    return [names.ar, names.en, ...?_otherNames[code]]
        .any((name) => matchesName(query, name));
  }
}
