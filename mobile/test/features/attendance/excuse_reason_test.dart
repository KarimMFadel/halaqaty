import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/attendance/domain/excuse_reason.dart';

// The server applies the same rule: see TestNormalizeExcuseReason in
// backend/internal/attendance/excuse_test.go.
void main() {
  for (final (name, reason, trimmed) in [
    ('surrounding spaces', ' \u00A0Ill\n', 'Ill'),
    ('one letter', 'ع', 'ع'),
    ('digits only', '39', '39'),
    ('punctuation only', '؟', '؟'),
    ('a zero width non-joiner in a word', 'می\u200Cروم', 'می\u200Cروم'),
    ('Arabic marks', 'مَرِضْتُ', 'مَرِضْتُ'),
    ('a joined emoji', '👨\u200D👩\u200D👧', '👨\u200D👩\u200D👧'),
    ('an emoji with a variation selector', '❤\uFE0F', '❤\uFE0F'),
    ('a direction mark before text', '\u200Fعذر', '\u200Fعذر'),
    ('a byte order mark before text', '\uFEFFعذر', '\uFEFFعذر'),
    ('500 code points', '😀' * 500, '😀' * 500),
  ]) {
    test('accepts $name', () {
      expect(isValidExcuseReason(reason), isTrue);
      expect(trimExcuseReason(reason), trimmed);
    });
  }

  for (final (name, reason) in [
    ('an empty text', ''),
    ('spaces', ' \t\n\u00A0\u3000'),
    ('a zero width space', '\u200B'),
    ('a direction mark', '\u200F'),
    ('a word joiner', '\u2060'),
    ('a byte order mark', '\uFEFF'),
    ('joiners between spaces', '\u200D \u200C'),
    ('a soft hyphen', '\u00AD'),
    ('a variation selector', '\uFE0F'),
    ('a Hangul filler', '\u3164'),
    ('a blank Braille pattern', '\u2800'),
    ('a null character', 'a\u0000b'),
    ('501 code points', '😀' * 501),
  ]) {
    test('refuses $name', () => expect(isValidExcuseReason(reason), isFalse));
  }

  test('counts code points, not characters or UTF-16 units', () {
    expect(excuseReasonLength(' 👨\u200D👩\u200D👧 '), 5);
    expect(excuseReasonLength('عُذر'), 4);
  });
}
