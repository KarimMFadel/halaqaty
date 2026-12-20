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
    switch (_nameKey(query)) {
      '' => false,
      final term => _nameKey(name).contains(term),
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
};

/// Reduces text to what students actually type: one form per letter, ASCII
/// digits, and no diacritics, hamza, spaces, or punctuation.
String _searchKey(String text) => _foldLetters(text)
    .replaceAll(RegExp('[^0-9a-zا-غف-ي]'), '')
    .replaceFirst(RegExp('^سوره'), '');

/// Keeps letters of every script, since names are not only Arabic or English.
String _nameKey(String name) => _foldLetters(name)
    .replaceAll(RegExp(r'[^\p{L}\p{N}]|ـ', unicode: true), '');

String _foldLetters(String text) => text
    .toLowerCase()
    .replaceAllMapped(RegExp('[٠-٩۰-۹]'), (m) => '${m[0]!.runes.single & 0xF}')
    .replaceAllMapped(RegExp('[أإآٱةىئؤ]'), (m) => _letterForms[m[0]]!);
