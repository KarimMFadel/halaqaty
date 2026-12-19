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
String _searchKey(String text) => text
    .toLowerCase()
    .replaceAllMapped(RegExp('[٠-٩۰-۹]'), (m) => '${m[0]!.runes.single & 0xF}')
    .replaceAllMapped(RegExp('[أإآٱةىئؤ]'), (m) => _letterForms[m[0]]!)
    .replaceAll(RegExp('[^0-9a-zا-غف-ي]'), '')
    .replaceFirst(RegExp('^سوره'), '');
