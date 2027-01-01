import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/home/domain/home_layout.dart';
import 'package:halaqaty_mobile/features/home/domain/home_models.dart';

const _passage = HomePassage(
  recitationId: 'recitation-1',
  range: (surahId: 68, fromAyah: 34, toSurahId: 68, toAyah: 52),
  steps: [],
);
const _milestone = (surahId: 70, ayahCount: 44, covered: 38);

HomeRevision _revision({required int stale}) =>
    (upTo7: 1, upTo14: 0, upTo21: 0, under30: 0, stale: stale);

/// The learning side with the named parts. `due` and `revised` are the two
/// states of the revision.
HomeLearning _learning(String parts) {
  bool has(String part) => parts.split(' ').contains(part);
  return HomeLearning(
    juz: const [],
    weakGrade: has('weak') ? _passage : null,
    milestone: has('milestone') ? _milestone : null,
    improvement: has('improvement') ? _passage : null,
    revision: has('due')
        ? _revision(stale: 2)
        : has('revised')
            ? _revision(stale: 0)
            : null,
  );
}

void main() {
  const weak = LearningCard.weakGrade;
  const milestone = LearningCard.milestone;
  const revision = LearningCard.revision;
  const improvement = LearningCard.improvement;

  for (final (parts, message, tiles) in [
    ('', null, <LearningCard>[]),
    ('improvement', improvement, <LearningCard>[]),
    ('due', revision, <LearningCard>[]),
    ('due improvement', revision, [improvement]),
    ('revised', null, [revision]),
    ('revised improvement', improvement, [revision]),
    ('milestone', milestone, <LearningCard>[]),
    ('milestone improvement', milestone, [improvement]),
    ('milestone due', milestone, [revision]),
    ('milestone due improvement', milestone, [improvement, revision]),
    ('milestone revised', milestone, [revision]),
    ('milestone revised improvement', milestone, [improvement, revision]),
    ('weak', weak, <LearningCard>[]),
    ('weak improvement', weak, <LearningCard>[]),
    ('weak due', weak, [revision]),
    ('weak due improvement', weak, [revision]),
    ('weak revised', weak, [revision]),
    ('weak revised improvement', weak, [revision]),
    ('weak milestone', weak, [milestone]),
    ('weak milestone improvement', weak, [milestone]),
    ('weak milestone due', weak, [milestone, revision]),
    ('weak milestone due improvement', weak, [milestone, revision]),
    ('weak milestone revised', weak, [milestone, revision]),
    ('weak milestone revised improvement', weak, [milestone, revision]),
  ]) {
    test('a student with "$parts" sees $message, then $tiles', () {
      final layout = layoutLearning(_learning(parts), hasBothRoles: false);
      expect(layout.message, message);
      expect(layout.tiles, tiles);
    });
  }

  test('the journey comes last, and after a weak grade the encouragement', () {
    LearningEnd? endOf(HomeLearning learning, {bool hasBothRoles = false}) =>
        layoutLearning(learning, hasBothRoles: hasBothRoles).end;

    HomeLearning weakWith({HomePassage? proof, int? steadySessions}) =>
        HomeLearning(
          juz: const [],
          weakGrade: _passage,
          proof: proof,
          steadySessions: steadySessions,
        );

    expect(endOf(_learning('')), LearningEnd.journey);
    expect(
        endOf(weakWith(proof: _passage, steadySessions: 5)), LearningEnd.proof);
    expect(endOf(weakWith(steadySessions: 5)), LearningEnd.steady);
    expect(endOf(weakWith()), isNull);
    expect(
        endOf(const HomeLearning(juz: [], proof: _passage, steadySessions: 5)),
        LearningEnd.journey,
        reason: 'the proof answers a weak grade only');
    expect(endOf(_learning('milestone'), hasBothRoles: true), isNull);
    expect(endOf(weakWith(proof: _passage), hasBothRoles: true), isNull);
  });

  for (final (hasSessions, needsSomeone, hasNews, tiles) in [
    (false, false, false, <CirclesCard>[]),
    (true, false, false, [CirclesCard.lastSessions]),
    (true, true, true, [CirclesCard.lastSessions, CirclesCard.needsYou]),
    (true, false, true, [CirclesCard.lastSessions, CirclesCard.goodNews]),
    (false, true, true, [CirclesCard.needsYou, CirclesCard.goodNews]),
    (false, false, true, [CirclesCard.goodNews]),
  ]) {
    test(
        'staff with sessions: $hasSessions, someone in need: $needsSomeone and '
        'news: $hasNews see $tiles', () {
      const student = (id: 'student-1', name: 'Omar');
      final circles = HomeCircles(
        canAssess: true,
        waiting: (joinRequests: [], excuses: [], assessments: []),
        lastSessions: hasSessions
            ? (circleId: 'circle-1', circleName: 'Al-Nour', sessions: [])
            : null,
        needsYou: [
          if (needsSomeone)
            (
              circleId: 'circle-1',
              circleName: 'Al-Nour',
              student: student,
              daysSince: 16,
              hasRecited: true,
            ),
        ],
        goodNews: hasNews ? (studentCount: 1, students: []) : null,
      );
      expect(layoutCircles(circles), tiles);
    });
  }
}
