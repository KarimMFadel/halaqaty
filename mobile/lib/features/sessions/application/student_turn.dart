import 'package:halaqaty_mobile/features/sessions/data/queue_api_client.dart';

/// Where the student stands in the current round.
enum StudentTurnKind {
  noRound,
  notInRound,
  waiting,
  chosen,
  reciting,
  finished,
  skipped,
  finishedByTeacher,
  optedOut,

  /// In the round, in a state that this version does not know.
  unknown,
}

/// The student's own turn, read from the queue (F-020 story 2).
class StudentTurn {
  const StudentTurn({
    required this.kind,
    this.entryId,
    this.before = 0,
    this.isNext = false,
    this.canAskToSkip = false,
  });

  final StudentTurnKind kind;

  /// The student's own entry, when they are in the round.
  final String? entryId;

  /// Waiting turns placed before the student's own, without the chosen one.
  final int before;

  /// The first waiting student of a started round, as the server counts it.
  final bool isNext;

  /// Only while waiting or chosen in an active round; the server checks again.
  final bool canAskToSkip;

  /// The student is up: chosen, or reciting.
  bool get isNow =>
      kind == StudentTurnKind.chosen || kind == StudentTurnKind.reciting;
}

/// Gives the student's state, how many are before them, and whether they may
/// ask to skip. It holds every rule so the view only draws it.
StudentTurn studentTurn(QueueState? queue, String? currentUserId) {
  if (queue == null) return const StudentTurn(kind: StudentTurnKind.noRound);
  final mine = currentUserId == null
      ? null
      : queue.entries
          .where((entry) => entry.studentId == currentUserId)
          .firstOrNull;
  StudentTurn turn(StudentTurnKind kind,
          {int before = 0, bool isNext = false, bool canAskToSkip = false}) =>
      StudentTurn(
        kind: kind,
        entryId: mine?.id,
        before: before,
        isNext: isNext,
        canAskToSkip: canAskToSkip,
      );

  if (mine == null) return turn(StudentTurnKind.notInRound);
  if (!queue.isKnownStage) return turn(StudentTurnKind.unknown);
  final finalized = queue.lifecycle == 'finalized';
  if (finalized && (mine.skippedByFinish || _unfinished(mine.status))) {
    // Under preserve_last_state an unfinished turn keeps its status; either
    // way the teacher ended the round, not this student's turn.
    return turn(StudentTurnKind.finishedByTeacher);
  }
  final active = queue.lifecycle == 'active';
  final waitingBefore = queue.entries
      .where((e) =>
          e.status == 'waiting' &&
          e.position < mine.position &&
          e.id != queue.selectedEntryId)
      .length;
  return switch (mine.status) {
    'waiting' when mine.id == queue.selectedEntryId =>
      turn(StudentTurnKind.chosen, canAskToSkip: active),
    'waiting' => turn(StudentTurnKind.waiting,
        before: waitingBefore,
        isNext: active && waitingBefore == 0,
        canAskToSkip: active),
    'reciting' => turn(StudentTurnKind.reciting),
    'completed' => turn(StudentTurnKind.finished),
    'skipped' => turn(StudentTurnKind.skipped),
    'opted_out' => turn(StudentTurnKind.optedOut),
    _ => turn(StudentTurnKind.unknown),
  };
}

bool _unfinished(String status) => status == 'waiting' || status == 'reciting';

/// Highlights a student's own microphone while their turn waits for it: chosen,
/// or reciting with it still off. The room never opens it for them (FR-018).
bool highlightMicrophone(QueueState? queue, String? currentUserId,
        {required bool isModerator}) =>
    !isModerator && studentTurn(queue, currentUserId).isNow;
