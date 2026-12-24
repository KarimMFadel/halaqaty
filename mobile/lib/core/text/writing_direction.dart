import 'dart:ui' show TextDirection;

/// The direction of the language a person wrote [text] in, which can differ
/// from the app's. Null without letters.
TextDirection? writingDirectionOf(String text) {
  final letter = RegExp(r'\p{L}', unicode: true).stringMatch(text);
  if (letter == null) return null;
  final isArabic = RegExp(r'\p{Script=Arabic}', unicode: true).hasMatch(letter);
  return isArabic ? TextDirection.rtl : TextDirection.ltr;
}
