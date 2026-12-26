import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/features/sessions/application/student_turn.dart';
import 'package:halaqaty_mobile/features/sessions/data/queue_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/domain/session_models.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room/room_stage.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room/student_turn.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room/turn_layout.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

enum QueueStudentPanelStatus {
  loading,
  empty,
  reconnecting,
  recoverableError,
  terminal,
  ready,
}

enum StudentOptOutStatus {
  notRequested,
  requesting,
  pending,
  declined,
  approved,
  autoApproved;

  /// Whether the student may still ask: not while an answer is awaited, nor
  /// after it was accepted.
  bool get canAsk =>
      this == notRequested || this == requesting || this == declined;
}

/// The student's turn view: the circle, their own turn, and the order
/// (F-020 story 2). It fills the height it is given.
class QueueStudentPanel extends StatelessWidget {
  const QueueStudentPanel({
    super.key,
    required this.queue,
    required this.myEntry,
    required this.status,
    required this.optOutStatus,
    required this.onRequestOptOut,
    this.participants = const [],
    this.isMicrophoneOn = false,
    this.dueRange,
  });

  final QueueState? queue;
  final QueueEntry? myEntry;
  final QueueStudentPanelStatus status;
  final StudentOptOutStatus optOutStatus;
  final VoidCallback onRequestOptOut;

  /// The people in the session, for the circle.
  final List<SessionParticipant> participants;
  final bool isMicrophoneOn;

  /// What is left of the student's own assignment for this round.
  final RecitationRange? dueRange;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final labels = _QueueLabels(rtl);
    final isTerminal = status == QueueStudentPanelStatus.terminal;
    final entries = _orderedEntries();
    final queue = this.queue;

    final current = currentTurn(queue);
    final turn = studentTurn(queue, myEntry?.studentId);
    // An empty round has nobody to wait behind: its card is the one before
    // any round.
    final isEmpty = status == QueueStudentPanelStatus.empty;
    final showsOptOut = !isTerminal && !isEmpty && _hasOptOutToShow;
    return TurnLayout(
      stage: RoomStage(
        queue: queue,
        participants: participants,
        isKnown: queue != null || isEmpty,
      ),
      children: [
        _StatusMessage(status: status, labels: labels),
        if (isEmpty || (queue != null && !isTerminal))
          StudentTurnCard(
            queue: isEmpty ? null : queue,
            me: myEntry?.studentId,
            isMicrophoneOn:
                status == QueueStudentPanelStatus.ready ? isMicrophoneOn : null,
            dueRange: dueRange,
            note: showsOptOut ? labels.optOutNote(optOutStatus) : null,
          ),
        if (entries.isNotEmpty) ...[
          Text(labels.title, style: Theme.of(context).textTheme.titleMedium),
          for (final entry in entries)
            OrderRow(
              key: Key('queueEntry-${entry.id}'),
              position: entry.position,
              positionLabel: entry.id == myEntry?.id
                  ? labels.yourPosition(entry.position)
                  : labels.position(entry.position),
              name: entry.studentName,
              isCurrent: entry.id == current?.id,
              isMine: entry.id == myEntry?.id,
              status: entry.id == current?.id && entry.status == 'waiting'
                  ? 'selected'
                  : entry.status,
              isLast: entry == entries.last,
              under: entry.grade == null && entry.gradeNotes == null
                  ? null
                  : Text(labels.grade(entry.grade, entry.gradeNotes),
                      semanticsLabel:
                          labels.gradeSpoken(entry.grade, entry.gradeNotes),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color:
                              Theme.of(context).colorScheme.onSurfaceVariant)),
              // A declined student may ask again while waiting (F-020
              // contracts/queue-changes.md).
              action: entry.id == myEntry?.id &&
                      showsOptOut &&
                      turn.canAskToSkip &&
                      optOutStatus.canAsk
                  ? _AskToSkip(
                      labels: labels,
                      isRequesting:
                          optOutStatus == StudentOptOutStatus.requesting,
                      // The queue is read-only while a snapshot is in flight
                      // or stale; only a ready queue accepts a request.
                      onRequest: status == QueueStudentPanelStatus.ready
                          ? onRequestOptOut
                          : null,
                    )
                  : null,
            ),
        ],
      ],
    );
  }

  /// The action shows only while the turn waits or is chosen in an active
  /// round (FR-009). A finished turn keeps nothing; one that was opted out of
  /// keeps only the answer; one that started keeps only "your turn stays".
  bool get _hasOptOutToShow => switch (myEntry?.status) {
        'completed' || 'skipped' => false,
        'opted_out' => optOutStatus == StudentOptOutStatus.approved ||
            optOutStatus == StudentOptOutStatus.autoApproved,
        'reciting' => optOutStatus == StudentOptOutStatus.declined,
        _ => studentTurn(queue, myEntry?.studentId).canAskToSkip ||
            (optOutStatus != StudentOptOutStatus.notRequested &&
                optOutStatus != StudentOptOutStatus.requesting),
      };

  /// Entries render in position order; the student's own row stays in place
  /// with emphasis instead of trailing below the peers.
  List<QueueEntry> _orderedEntries() {
    final entries = [...?queue?.entries];
    final mine = myEntry;
    if (mine != null && !entries.any((entry) => entry.id == mine.id)) {
      entries.add(mine);
    }
    entries.sort((a, b) => a.position.compareTo(b.position));
    return entries;
  }
}

class _StatusMessage extends StatelessWidget {
  const _StatusMessage({required this.status, required this.labels});

  final QueueStudentPanelStatus status;
  final _QueueLabels labels;

  @override
  Widget build(BuildContext context) {
    final message = switch (status) {
      QueueStudentPanelStatus.loading => labels.loading,
      // The student's card says it.
      QueueStudentPanelStatus.empty => null,
      // The room's own notice says it.
      QueueStudentPanelStatus.reconnecting => null,
      QueueStudentPanelStatus.recoverableError => labels.recoverableError,
      QueueStudentPanelStatus.terminal => labels.terminal,
      QueueStudentPanelStatus.ready => null,
    };
    if (message == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(message, style: Theme.of(context).textTheme.bodyMedium),
    );
  }
}

/// The request to skip, on the student's own row.
class _AskToSkip extends StatelessWidget {
  const _AskToSkip({
    required this.labels,
    required this.isRequesting,
    required this.onRequest,
  });

  final _QueueLabels labels;
  final bool isRequesting;

  /// Null while the queue is loading, reconnecting, or stale: the action
  /// stays visible but disabled.
  final VoidCallback? onRequest;

  @override
  Widget build(BuildContext context) => TextButton(
        key: const Key('askToSkip'),
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 8),
        ),
        onPressed: isRequesting ? null : onRequest,
        child:
            Text(isRequesting ? labels.optOutRequesting : labels.optOutAction),
      );
}

class _QueueLabels {
  const _QueueLabels(this.rtl);

  final bool rtl;

  String get title => rtl ? SessionUiLabels.queueTitle : 'Recitation order';
  String get loading => rtl ? SessionUiLabels.queueLoading : 'Loading queue...';
  String get recoverableError =>
      rtl ? SessionUiLabels.queueUpdateFailed : 'Unable to update queue';
  String get terminal =>
      rtl ? SessionUiLabels.queueEnded : 'Recitation round ended';
  String get optOutAction =>
      rtl ? SessionUiLabels.optOutAction : 'Skip my turn';
  String get optOutRequesting =>
      rtl ? SessionUiLabels.optOutRequesting : 'Sending your request...';

  /// What the card says about a skip request. An accepted one is already
  /// the card's own title.
  String? optOutNote(StudentOptOutStatus status) => switch (status) {
        StudentOptOutStatus.pending => rtl
            ? SessionUiLabels.optOutPending
            : 'Waiting for the teacher to answer your request',
        StudentOptOutStatus.declined => rtl
            ? SessionUiLabels.optOutDeclined
            : 'Your turn stays saved for you',
        StudentOptOutStatus.autoApproved =>
          rtl ? SessionUiLabels.optOutAutoApproved : 'Accepted automatically',
        _ => null,
      };

  String yourPosition(int position) =>
      rtl ? SessionUiLabels.yourPosition(position) : 'Your position: $position';

  String position(int position) =>
      rtl ? SessionUiLabels.position(position) : 'Position $position';

  String grade(String? value, String? notes) => [
        if (value != null) SessionUiLabels.gradeLabel(value, rtl),
        if (notes != null && notes.isNotEmpty)
          rtl ? 'ملاحظة: $notes' : 'Note: $notes',
      ].join(' · ');

  /// [grade], saying that the first word is a grade.
  String gradeSpoken(String? value, String? notes) => value == null
      ? grade(value, notes)
      : '${rtl ? 'التقييم' : 'Grade'}: ${grade(value, notes)}';
}
