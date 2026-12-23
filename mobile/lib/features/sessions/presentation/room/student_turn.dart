import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:halaqaty_mobile/features/sessions/data/queue_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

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
}

/// The student's own turn, read from the queue (F-020 story 2).
class StudentTurn {
  const StudentTurn({
    required this.kind,
    this.entryId,
    this.before = 0,
    this.canAskToSkip = false,
  });

  final StudentTurnKind kind;

  /// The student's own entry, when they are in the round.
  final String? entryId;

  /// Waiting turns placed before the student's own.
  final int before;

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
          {int before = 0, bool canAskToSkip = false}) =>
      StudentTurn(
        kind: kind,
        entryId: mine?.id,
        before: before,
        canAskToSkip: canAskToSkip,
      );

  if (mine == null) return turn(StudentTurnKind.notInRound);
  final finalized = queue.lifecycle == 'finalized';
  if (finalized && (mine.skippedByFinish || _unfinished(mine.status))) {
    // Under preserve_last_state an unfinished turn keeps its status; either
    // way the teacher ended the round, not this student's turn.
    return turn(StudentTurnKind.finishedByTeacher);
  }
  final active = queue.lifecycle == 'active';
  final waitingBefore = queue.entries
      .where((e) => e.status == 'waiting' && e.position < mine.position)
      .length;
  return switch (mine.status) {
    'waiting' when mine.id == queue.selectedEntryId =>
      turn(StudentTurnKind.chosen, canAskToSkip: active),
    'waiting' => turn(StudentTurnKind.waiting,
        before: waitingBefore, canAskToSkip: active),
    'reciting' => turn(StudentTurnKind.reciting),
    'completed' => turn(StudentTurnKind.finished),
    'skipped' => turn(StudentTurnKind.skipped),
    'opted_out' => turn(StudentTurnKind.optedOut),
    _ => turn(StudentTurnKind.notInRound),
  };
}

bool _unfinished(String status) => status == 'waiting' || status == 'reciting';

/// Highlights a student's own microphone while their turn waits for it: chosen,
/// or reciting with it still off. The room never opens it for them (FR-018).
bool highlightMicrophone(QueueState? queue, String? currentUserId,
        {required bool isModerator}) =>
    !isModerator && studentTurn(queue, currentUserId).isNow;

/// The student's own turn in words, on a card that stands out when it is
/// time to act (F-020 story 2).
class StudentTurnCard extends StatefulWidget {
  const StudentTurnCard({
    super.key,
    required this.queue,
    required this.me,
    this.isMicrophoneOn = false,
    this.note,
  });

  /// Null before the teacher prepares a round.
  final QueueState? queue;
  final String? me;

  /// Null while the connection is down, when nobody can be told to speak.
  final bool? isMicrophoneOn;

  /// The answer to a skip request, or that it is still waiting.
  final String? note;

  @override
  State<StudentTurnCard> createState() => _StudentTurnCardState();
}

class _StudentTurnCardState extends State<StudentTurnCard> {
  String? _announcedEntry;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _announce());
  }

  @override
  void didUpdateWidget(StudentTurnCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _announce();
  }

  /// A new turn is announced once (FR-022): the same chosen entry is never
  /// announced again on a later update.
  void _announce() {
    if (!mounted) return;
    final turn = studentTurn(widget.queue, widget.me);
    if (turn.kind != StudentTurnKind.chosen) return;
    final key = '${widget.queue?.roundId}/${turn.entryId}';
    if (_announcedEntry == key) return;
    _announcedEntry = key;
    final direction = Directionality.of(context);
    unawaited(SemanticsService.sendAnnouncement(
      View.of(context),
      SessionUiLabels.yourTurnNow(direction == TextDirection.rtl),
      direction,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final turn = studentTurn(widget.queue, widget.me);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (title, detail) = _words(turn, rtl);
    final ink = turn.isNow ? scheme.onSecondaryContainer : scheme.onSurface;
    return Container(
      key: const Key('studentTurnCard'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: turn.isNow ? scheme.secondaryContainer : scheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: turn.isNow ? null : Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: true,
            liveRegion: true,
            child: Text(title,
                style: theme.textTheme.titleMedium?.copyWith(color: ink)),
          ),
          if (detail != null)
            Text(detail,
                style: theme.textTheme.bodyMedium?.copyWith(color: ink)),
          if (widget.note case final note?)
            Semantics(
              container: true,
              liveRegion: true,
              label: note,
              child: ExcludeSemantics(
                child: Text(note,
                    style: theme.textTheme.bodyMedium?.copyWith(color: ink)),
              ),
            ),
        ],
      ),
    );
  }

  (String, String?) _words(StudentTurn turn, bool rtl) {
    final microphone = switch (widget.isMicrophoneOn) {
      null => null,
      true => SessionUiLabels.beginReciting(rtl),
      false => SessionUiLabels.turnOnBelow(rtl),
    };
    return switch (turn.kind) {
      StudentTurnKind.noRound => (
          SessionUiLabels.inTheCircle(rtl),
          rtl
              ? SessionUiLabels.queueEmptyGuidance
              : 'Your turn appears here when the teacher prepares the round.'
        ),
      StudentTurnKind.notInRound => (SessionUiLabels.notInRound(rtl), null),
      StudentTurnKind.waiting => (
          SessionUiLabels.studentsBefore(turn.before, rtl),
          null
        ),
      StudentTurnKind.chosen => (SessionUiLabels.getReady(rtl), microphone),
      StudentTurnKind.reciting => (
          SessionUiLabels.youAreReciting(rtl),
          microphone
        ),
      StudentTurnKind.finished => (
          SessionUiLabels.yourTurnDone(rtl),
          switch (widget.queue?.entries
              .where((entry) => entry.id == turn.entryId)
              .firstOrNull
              ?.grade) {
            null => null,
            final grade => '${rtl ? 'التقييم' : 'Grade'}: '
                '${SessionUiLabels.gradeLabel(grade, rtl)}',
          }
        ),
      StudentTurnKind.skipped => (SessionUiLabels.yourTurnSkipped(rtl), null),
      StudentTurnKind.finishedByTeacher => (
          SessionUiLabels.teacherFinishedRound(rtl),
          null
        ),
      StudentTurnKind.optedOut => (
          SessionUiLabels.youOptedOut(rtl),
          SessionUiLabels.keepListening(rtl)
        ),
    };
  }
}
