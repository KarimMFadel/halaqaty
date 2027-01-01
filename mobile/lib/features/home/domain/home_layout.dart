import 'package:halaqaty_mobile/features/home/domain/home_models.dart';

enum LearningCard { weakGrade, milestone, revision, improvement }

/// The last part of the learning side.
enum LearningEnd { journey, proof, steady }

typedef LearningLayout = ({
  LearningCard? message,
  List<LearningCard> tiles,
  LearningEnd? end,
});

/// Chooses what the learning side shows, in the sample's order (FR-011). A
/// person with both roles has no last part.
LearningLayout layoutLearning(HomeLearning learning,
    {required bool hasBothRoles}) {
  final isWeak = learning.weakGrade != null;
  final hasMilestone = learning.milestone != null;
  final hasImprovement = learning.improvement != null;
  final revision = learning.revision;
  final message = isWeak
      ? LearningCard.weakGrade
      : hasMilestone
          ? LearningCard.milestone
          : (revision?.stale ?? 0) > 0
              ? LearningCard.revision
              : hasImprovement
                  ? LearningCard.improvement
                  : null;
  return (
    message: message,
    tiles: [
      if (isWeak && hasMilestone) LearningCard.milestone,
      if (!isWeak && hasImprovement) LearningCard.improvement,
      if (revision != null) LearningCard.revision,
    ]..remove(message),
    end: hasBothRoles
        ? null
        : !isWeak
            ? LearningEnd.journey
            : learning.proof != null
                ? LearningEnd.proof
                : learning.steadySessions != null
                    ? LearningEnd.steady
                    : null,
  );
}

enum CirclesCard { lastSessions, needsYou, goodNews }

/// Chooses the two tiles of the circles side: the good news takes the place of
/// a tile without data (FR-017).
List<CirclesCard> layoutCircles(HomeCircles circles) => [
      if (circles.lastSessions != null) CirclesCard.lastSessions,
      if (circles.needsYou.isNotEmpty) CirclesCard.needsYou,
      if (circles.goodNews != null) CirclesCard.goodNews,
    ].take(2).toList();
