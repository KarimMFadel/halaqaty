import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_models.dart';

/// The parts of a next assignment, in the order shown.
enum AssignmentPart {
  newMemorization('new_memorization'),
  nearRevision('revision'),
  farRevision('old_revision');

  const AssignmentPart(this.wire);

  /// The round type this part is recited in.
  final String wire;
}

/// A part as staff set it. [rest] is what is left once some was recited.
typedef OpenPart = ({RecitationRange range, RecitationRange? rest});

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
  final named = Map.fromEntries(parseProgressList(
      rows, (json) => MapEntry(json['part'] as String, _openPart(json))));
  return {
    for (final part in AssignmentPart.values)
      if (named[part.wire] case final open?) part: open,
  };
}

OpenPart _openPart(Map<String, dynamic> json) => (
      range: recitationRangeFromJson(json['range'] as Map<String, dynamic>),
      rest: switch (json['rest']) {
        final Map<String, dynamic> rest => recitationRangeFromJson(rest),
        _ => null,
      },
    );
