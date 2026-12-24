import 'package:halaqaty_mobile/core/text/ascii_digits.dart';

/// Whether [query] matches a Surah by number, Arabic name, or transliteration.
/// An empty query matches every Surah.
bool matchesSurah(
  String query, {
  required int number,
  required String nameArabic,
  required String nameTransliterated,
}) {
  if (query.trim().isEmpty) return true;
  final term = _searchKey(query);
  if (term.isEmpty) return false;
  if (int.tryParse(term) != null) return '$number'.contains(term);
  return _searchKey(nameArabic).contains(term) ||
      _searchKey(nameTransliterated).contains(term);
}

/// Whether [number] contains the digits of [query], in Arabic or Latin script.
/// An empty query matches every number.
bool matchesNumber(String query, int number) {
  if (query.trim().isEmpty) return true;
  final term = _searchKey(query);
  return term.isNotEmpty && '$number'.contains(term);
}

/// Whether [name] contains [query] in any Arabic spelling. An empty query
/// matches every name.
bool matchesName(String query, String name) =>
    query.trim().isEmpty ||
    switch (nameKey(query)) {
      '' => false,
      final term => nameKey(name).contains(term),
    };

const _letterForms = {
  'أ': 'ا',
  'إ': 'ا',
  'آ': 'ا',
  'ٱ': 'ا',
  'ة': 'ه',
  'ى': 'ي',
  'ئ': 'ي',
  'ؤ': 'و',
  'å': 'a',
  'ã': 'a',
  'ç': 'c',
  'é': 'e',
  'í': 'i',
  'ô': 'o',
  'ü': 'u',
};

final _foldedLetters = RegExp('[${_letterForms.keys.join()}]');

/// Reduces text to what students actually type: one form per letter, ASCII
/// digits, and no diacritics, hamza, spaces, or punctuation.
String _searchKey(String text) => _foldLetters(text)
    .replaceAll(RegExp('[^0-9a-zا-غف-ي]'), '')
    .replaceFirst(RegExp('^سوره'), '');

/// One spelling of [name], to search or sort it by.
///
/// Keeps letters of every script, since names are not only Arabic or English.
String nameKey(String name) => _foldLetters(name)
    .replaceAll(RegExp(r'[^\p{L}\p{N}]|ـ', unicode: true), '');

String _foldLetters(String text) => withAsciiDigits(text.toLowerCase())
    .replaceAllMapped(_foldedLetters, (m) => _letterForms[m[0]]!);
