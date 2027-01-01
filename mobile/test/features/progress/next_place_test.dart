import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/features/progress/domain/next_place.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_models.dart';
import 'package:halaqaty_mobile/features/progress/domain/quran_divisions.dart';
import 'package:halaqaty_mobile/features/progress/domain/session_summary.dart';

import '../../widget/progress/progress_test_app.dart';

RecitationRange _range(int surah, int from, int to, {int? toSurah}) => (
      surahId: surah,
      fromAyah: from,
      toSurahId: toSurah ?? surah,
      toAyah: to,
    );

void main() {
  final divisions = QuranDivisions.fromJson(quranDivisionsJson());

  group('the place after a range', () {
    for (final (name, last, next) in [
      ('inside a Surah: its rest', _range(67, 1, 10), _range(67, 11, 30)),
      ('one Ayah before the end', _range(67, 1, 29), _range(67, 30, 30)),
      (
        'the end of a Surah: the next one',
        _range(67, 20, 30),
        _range(68, 1, 52)
      ),
      (
        'inside the second Surah',
        _range(78, 30, 20, toSurah: 79),
        _range(79, 21, 46)
      ),
      (
        'the end of the second Surah',
        _range(68, 1, 52, toSurah: 69),
        _range(70, 1, 44)
      ),
      ('the end of the Quran: nothing', _range(112, 1, 6, toSurah: 114), null),
      ("a Rub' inside a Surah", _range(2, 26, 43), _range(2, 44, 59)),
      ("a Rub' across Surahs", _range(1, 1, 25, toSurah: 2), _range(2, 26, 43)),
      (
        'a Hizb',
        _range(1, 1, 74, toSurah: 2),
        _range(2, 75, 141),
      ),
      (
        "a Rub' that ends with a Surah",
        _range(78, 1, 46, toSurah: 79),
        _range(80, 1, 29, toSurah: 81)
      ),
      ('the last Juz: nothing', _range(78, 1, 6, toSurah: 114), null),
    ]) {
      test(name, () => expect(rangeAfter(last, divisions), next));
    }

    test('a whole Surah leads to the next Surah, even where it is a Rub\'', () {
      Json segment(int surah, int from, int to, int rub) => {
            'surah_id': surah,
            'from_ayah': from,
            'to_ayah': to,
            'juz': 29,
            'hizb': 57,
            'rub': rub,
          };
      final realQuarters = QuranDivisions.fromJson({
        'juz_names': juzNames,
        'segments': [
          segment(68, 1, 52, 226),
          segment(69, 1, 52, 227),
          segment(70, 1, 18, 227),
        ],
      });
      expect(rangeAfter(_range(68, 1, 52), realQuarters), _range(69, 1, 52));
    });

    test('without divisions, a Rub\' is a range like any other', () {
      expect(rangeAfter(_range(2, 26, 43), null), _range(2, 44, 286));
    });
  });

  group('what the student recited last in a part', () {
    SessionHistoryItem session(List<Json> recitations) =>
        SessionHistoryItem.fromJson(sessionJson('s', recitations: recitations));

    test('is the latest of that kind only', () {
      final sessions = [
        session([
          recitationJson('near', from: 1, to: 5),
          recitationJson('early',
              type: 'new_memorization',
              to: 5,
              completedAt: '2026-12-17T17:10:00Z'),
          recitationJson('late',
              type: 'new_memorization',
              from: 6,
              to: 9,
              completedAt: '2026-12-17T17:50:00Z'),
        ]),
        session([
          recitationJson('old',
              type: 'new_memorization',
              to: 1,
              completedAt: '2026-12-10T17:50:00Z'),
        ]),
      ];
      expect(lastRecitation(sessions, 'new_memorization')?.id, 'late');
      expect(lastRecitation(sessions, 'revision')?.id, 'near');
      expect(lastRecitation(sessions, 'old_revision'), isNull);
    });

    test('is recited again after the grade "Repeat"', () {
      Recitation graded(String? grade) => Recitation.fromJson(
          recitationJson('r', from: 1, to: 10, grade: grade));
      expect(placeAfter(graded('repeat'), divisions), _range(67, 1, 10));
      expect(placeAfter(graded('good'), divisions), _range(67, 11, 30));
      expect(placeAfter(graded(null), divisions), _range(67, 11, 30));
      expect(placeAfter(null, divisions), isNull);
    });

    test('keeps the Surah where it ended', () {
      final recitation = Recitation.fromJson(
          recitationJson('r', surah: 78, from: 30, to: 20, toSurah: 79));
      expect(placeAfter(recitation, divisions), _range(79, 21, 46));
    });
  });

  group('the direction of memorisation', () {
    /// The place after [recited], from the oldest recitation to the newest.
    RecitationRange? after(String type, List<RecitationRange> recited,
            {String grade = 'good'}) =>
        nextPlace([
          SessionHistoryItem.fromJson(sessionJson('s', recitations: [
            for (final (day, range) in recited.indexed)
              recitationJson('r$day',
                  surah: range.surahId,
                  from: range.fromAyah,
                  to: range.toAyah,
                  toSurah: range.toSurahId,
                  type: type,
                  grade: grade,
                  completedAt: '2026-12-${10 + day}T17:30:00Z'),
          ])),
        ], type, divisions);

    for (final (name, recited, next) in [
      (
        'upward: the Surah before',
        [_range(114, 1, 6), _range(113, 1, 5)],
        _range(112, 1, 4)
      ),
      (
        'upward, the last Surah in two parts',
        [_range(114, 1, 6), _range(113, 1, 3), _range(113, 4, 5)],
        _range(112, 1, 4)
      ),
      (
        'upward, two Surahs at a time',
        [_range(113, 1, 6, toSurah: 114), _range(111, 1, 4, toSurah: 112)],
        _range(110, 1, 3)
      ),
      (
        'upward, inside a Surah: its rest',
        [_range(114, 1, 6), _range(113, 1, 3)],
        _range(113, 4, 5)
      ),
      (
        'downward: the next Surah',
        [_range(112, 1, 4), _range(113, 1, 5)],
        _range(114, 1, 6)
      ),
      ('one Surah only: the next one', [_range(113, 1, 5)], _range(114, 1, 6)),
      (
        'a jump to another place: the next one',
        [_range(114, 1, 6), _range(67, 1, 30)],
        _range(68, 1, 52)
      ),
      (
        'before Al-Fatihah there is nothing: the next one',
        [_range(2, 1, 286), _range(1, 1, 7)],
        _range(2, 1, 286)
      ),
    ]) {
      test(name, () => expect(after('new_memorization', recited), next));
    }

    test('does not matter in revision, nor after the grade "Repeat"', () {
      final recited = [_range(114, 1, 6), _range(113, 1, 5)];
      expect(after('revision', recited), _range(114, 1, 6));
      expect(after('new_memorization', recited, grade: 'repeat'),
          _range(113, 1, 5));
    });
  });

  group("the circle's last round of a kind", () {
    List<SessionTurn> turns(List<Json> recitations) => [
          for (final json in recitations)
            (
              studentId: 'student',
              studentName: 'يوسف',
              recitation: Recitation.fromJson(json),
            ),
        ];

    test('is the range that most students recited in the latest session', () {
      final sessions = [
        turns([recitationJson('test', type: 'test', to: 2)]),
        turns([
          recitationJson('a', to: 15),
          recitationJson('b', to: 15),
          recitationJson('stopped-early', to: 4),
        ]),
        turns([recitationJson('older', to: 30)]),
      ];
      expect(lastRoundRange(sessions, 'revision'), _range(67, 1, 15));
      expect(lastRoundRange(sessions, 'test'), _range(67, 1, 2));
      expect(lastRoundRange(sessions, 'old_revision'), isNull);
    });

    test('is the later one when no range is more common', () {
      final session = turns([
        recitationJson('first', to: 15),
        recitationJson('second', from: 16, to: 20),
      ]);
      expect(lastRoundRange([session], 'revision'), _range(67, 16, 20));
    });
  });
}
