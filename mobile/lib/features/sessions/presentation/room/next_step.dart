import 'package:halaqaty_mobile/features/sessions/data/queue_api_client.dart';

/// The actions the teacher's main button, or the one beside it, can take.
enum NextStepAction {
  prepareRound,
  next,
  start,
  finishRecitation,
  skip,
  saveGrade,
  back,
  startRound,
  prepareNewRound,
}

/// One main button for the moment, and at most one beside it (F-020 story 3).
class NextStep {
  const NextStep({
    this.main,
    this.beside,
    this.mainEnabled = true,
    this.entryId,
    this.studentName,
    this.roundNumber,
    this.skipNeedsConfirmation = false,
  });

  /// Null when the moment has no turn action, such as an empty round.
  final NextStepAction? main;
  final NextStepAction? beside;

  /// False when nobody may press it, such as grading one's own recitation.
  final bool mainEnabled;

  /// The turn the buttons act on.
  final String? entryId;

  /// The student the main button names; null for an erased student.
  final String? studentName;

  /// The prepared round that Start round *n* starts.
  final int? roundNumber;

  /// Skipping a student who already started is asked once, by name.
  final bool skipNeedsConfirmation;
}

/// Maps the queue to the teacher's next step. It holds every rule, so the
/// widget only draws it. [gradingEntryId] is the turn whose grade, or recited
/// range in a round without grades, the teacher opened after the recitation.
NextStep teacherNextStep(
  QueueState? queue, {
  required String? currentUserId,
  String? gradingEntryId,
}) {
  if (queue == null) return const NextStep(main: NextStepAction.prepareRound);
  if (queue.lifecycle == 'finalized') {
    return const NextStep(main: NextStepAction.prepareNewRound);
  }
  if (queue.lifecycle != 'active') return const NextStep();

  final entries = [...queue.entries]
    ..sort((a, b) => a.position.compareTo(b.position));
  QueueEntry? current;
  for (final entry in entries) {
    if (entry.status == 'reciting' ||
        (entry.id == queue.selectedEntryId && entry.status == 'waiting')) {
      current = entry;
      break;
    }
  }

  if (current != null) {
    final reciting = current.status == 'reciting';
    if (!reciting) {
      return NextStep(
        main: NextStepAction.start,
        beside: NextStepAction.skip,
        entryId: current.id,
        studentName: current.studentName,
      );
    }
    // Nobody grades their own recitation or an erased student's.
    final cannotGrade =
        current.studentId == null || current.studentId == currentUserId;
    final canFinish = !(queue.gradingRequired && cannotGrade);
    if (gradingEntryId == current.id && canFinish) {
      return NextStep(
        main: NextStepAction.saveGrade,
        beside: NextStepAction.back,
        entryId: current.id,
        studentName: current.studentName,
      );
    }
    return NextStep(
      main: NextStepAction.finishRecitation,
      beside: NextStepAction.skip,
      mainEnabled: canFinish,
      entryId: current.id,
      studentName: current.studentName,
      skipNeedsConfirmation: true,
    );
  }

  for (final entry in entries) {
    if (entry.status == 'waiting') {
      return NextStep(
        main: NextStepAction.next,
        entryId: entry.id,
        studentName: entry.studentName,
      );
    }
  }
  // An active round with nobody in it waits; it is not counted as ended.
  if (entries.isEmpty) return const NextStep();
  // Starting the next round would end this one without a question.
  if (queue.hasUnknownTurn) return const NextStep();
  if (queue.nextPrepared case final prepared?) {
    return NextStep(
      main: NextStepAction.startRound,
      roundNumber: prepared.roundNumber,
    );
  }
  return const NextStep(main: NextStepAction.prepareNewRound);
}
