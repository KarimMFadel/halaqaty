import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_models.dart';

/// The parts of a next assignment, in the order shown.
enum AssignmentPart {
  newMemorization('new_memorization'),
  nearRevision('revision'),
  farRevision('old_revision'),

  /// A part that this version does not know. It is shown and never sent.
  unknown('');

  const AssignmentPart(this.wire);

  /// The round type this part is recited in.
  final String wire;

  /// The parts this version can set.
  static final settable =
      values.where((part) => part != unknown).toList(growable: false);

  /// The part recited in a round of [roundType]; none in a test round.
  static AssignmentPart? ofRound(String? roundType) =>
      values.where((part) => part.wire == roundType).firstOrNull;
}

/// A part as staff set it at [setAt]. [rest] is what is left once some was
/// recited.
typedef OpenPart = ({
  RecitationRange range,
  RecitationRange? rest,
  DateTime setAt,
});

/// The parts still open for one student in one circle.
typedef OpenParts = Map<AssignmentPart, OpenPart>;

/// What the signed-in student prepares for one circle.
typedef MyAssignment = ({String circleId, String circleName, OpenParts parts});

MyAssignment myAssignmentFromJson(Map<String, dynamic> json) => (
      circleId: json['circle_id'] as String,
      circleName: json['circle_name'] as String,
      parts: openPartsFromJson(json['parts']),
    );

OpenParts openPartsFromJson(Object? rows) {
  final stored = Map.fromEntries(parseProgressList(
      rows,
      (json) => MapEntry(
          AssignmentPart.ofRound(json['part'] as String) ??
              AssignmentPart.unknown,
          _openPart(json))));
  return {
    for (final part in AssignmentPart.values)
      if (stored[part] case final open?) part: open,
  };
}

OpenPart _openPart(Map<String, dynamic> json) => (
      range: recitationRangeFromJson(json['range'] as Map<String, dynamic>),
      rest: switch (json['rest']) {
        final Map<String, dynamic> rest => recitationRangeFromJson(rest),
        _ => null,
      },
      setAt: DateTime.parse(json['set_at'] as String),
    );

/// What is left of [part] for a turn in a session that began at
/// [sessionStart]. A part set later is for the next session, and nothing is
/// known to be due while the start is unknown.
RecitationRange? dueRange(
  OpenParts? parts,
  AssignmentPart? part, {
  required DateTime? sessionStart,
}) {
  final open = parts?[part];
  if (open == null || sessionStart == null) return null;
  return open.setAt.isBefore(sessionStart) ? open.rest ?? open.range : null;
}
