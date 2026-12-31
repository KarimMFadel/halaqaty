import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/core/deleted_user.dart';
import 'package:halaqaty_mobile/core/design/wait_stages.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/features/progress/domain/next_assignment.dart';
import 'package:halaqaty_mobile/features/sessions/data/queue_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/queue/queue_grading_panel.dart';
import 'package:halaqaty_mobile/features/sessions/domain/session_models.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room/next_step.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room/room_stage.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room/turn_layout.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

enum QueueManagerPanelStatus {
  loading,
  empty,
  reconnecting,
  recoverableError,
  terminal,
  ready,
}

/// A prepared round whose order a teacher may change: the one shown, or the
/// one waiting behind the running round ([roundId] set).
typedef QueueReorderTarget = ({
  String? roundId,
  int roundNumber,
  int version,
  List<QueuePreorderItem> preorder,
});

/// The teacher's turn view: the circle, the order, one main button for the
/// moment with at most one beside it fixed at the bottom, and the rest under
/// Manage round (F-020 story 3). It fills the height it is given.
class QueueManagerPanel extends StatelessWidget {
  const QueueManagerPanel({
    super.key,
    required this.queue,
    required this.status,
    this.participants = const [],
    this.preparedRoundNumber,
    this.currentUserId,
    this.gradingEntryId,
    this.dueRange,
    this.isLoadingAssignments = false,
    this.onRetryAssignments,
    required this.onPrepare,
    required this.onReorder,
    required this.onMove,
    required this.onAdvance,
    required this.onStart,
    required this.onSkip,
    required this.onBeginGrading,
    required this.onCompleteWithoutGrade,
    required this.onSaveGrade,
    required this.onCancelGrading,
    required this.onFinishRound,
    required this.onEditPolicy,
    this.onCorrect,
    required this.onAnswerOptOut,
    this.isAnsweringOptOut = false,
  });

  final QueueState? queue;
  final QueueManagerPanelStatus status;

  /// The people in the session, for the circle.
  final List<SessionParticipant> participants;

  /// The round this teacher just prepared, until the queue itself names it.
  final int? preparedRoundNumber;

  /// Nobody grades their own recitation, for example after a change of role.
  final String? currentUserId;

  /// The reciting turn whose grade, or recited range, is open in place.
  final String? gradingEntryId;

  /// What is left of the current student's assignment for this round.
  final RecitationRange? dueRange;

  /// Whether [dueRange] may still arrive.
  final bool isLoadingAssignments;

  /// Set when the assignments could not be loaded, so the round's range is
  /// used.
  final VoidCallback? onRetryAssignments;
  final VoidCallback onPrepare;
  final ValueChanged<QueueReorderTarget> onReorder;
  final VoidCallback onMove;

  /// Chooses the next student; a chosen one who has not started keeps
  /// their turn.
  final VoidCallback onAdvance;
  final VoidCallback onStart;
  final VoidCallback onSkip;
  final ValueChanged<String> onBeginGrading;
  final ValueChanged<String> onCompleteWithoutGrade;
  final void Function(String entryId, String? grade, String? notes,
      RecitationRange? recitedRange) onSaveGrade;
  final VoidCallback onCancelGrading;

  /// Finishes the round shown; asked first unless every turn has ended.
  final VoidCallback onFinishRound;
  final VoidCallback onEditPolicy;
  final ValueChanged<String>? onCorrect;

  /// Accepts the opt-out request on an entry, or keeps the turn.
  final void Function(String entryId, bool approve) onAnswerOptOut;
  final bool isAnsweringOptOut;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final labels = _QueueLabels(rtl);
    final queue = this.queue;
    final isTerminal = status == QueueManagerPanelStatus.terminal;
    final interactive = status == QueueManagerPanelStatus.ready;
    final entries = [...?queue?.entries]
      ..sort((a, b) => a.position.compareTo(b.position));
    final preorder = List<QueuePreorderItem>.of(
        queue?.preorder ?? const <QueuePreorderItem>[])
      ..sort((a, b) => a.position.compareTo(b.position));
    final step = teacherNextStep(queue,
        currentUserId: currentUserId, gradingEntryId: gradingEntryId);
    final current = currentTurn(queue);
    final grading = !isTerminal && step.main == NextStepAction.saveGrade
        ? entries.where((e) => e.id == step.entryId).firstOrNull
        : null;
    final stage = RoomStage(
      queue: queue,
      participants: participants,
      isKnown: queue != null || status == QueueManagerPanelStatus.empty,
      small: true,
      asLine: grading != null,
    );
    // The running queue names the round behind it; right after preparing,
    // the answer to that command does.
    final prepared = queue?.nextPrepared?.roundNumber ?? preparedRoundNumber;
    final preparedLine = prepared == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(
              container: true,
              liveRegion: true,
              child: Text(SessionUiLabels.roundPrepared(prepared, rtl),
                  key: const Key('queueNextPrepared')),
            ),
          );
    final part = AssignmentPart.ofRound(queue?.roundType);
    final hasPart = !isTerminal && current != null && part != null;
    final assignmentsNote = switch (onRetryAssignments) {
      _ when !hasPart => null,
      final onRetry? => _AssignmentsFailed(onRetry: onRetry, rtl: rtl),
      // A short load says nothing, so the order does not move down and back.
      null when isLoadingAssignments => WaitStages(
          builder: (_, stage) => stage == WaitStage.blank
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Semantics(
                    container: true,
                    liveRegion: true,
                    child: Text(rtl
                        ? 'جارٍ تحميل واجب الطالب…'
                        : "Loading the student's assignment…"),
                  ),
                ),
        ),
      null => null,
    };
    if (grading != null && queue != null) {
      return QueueGradingPanel(
        key: ValueKey('grading-${grading.id}'),
        entry: grading,
        assignedRange: queue.range,
        dueRange: dueRange,
        asksGrade: queue.gradingRequired,
        gradingRequired: queue.gradingRequired,
        lifecycle: queue.lifecycle,
        enabled: interactive,
        onComplete: (grade, notes, range) =>
            onSaveGrade(grading.id, grade, notes, range),
        onCorrect: (_, __, ___) {},
        onBack: onCancelGrading,
        layout: (fields, buttons) => TurnLayout(
          stage: stage,
          dock: buttons,
          children: [
            _StatusMessage(status: status, labels: labels),
            if (assignmentsNote != null) assignmentsNote,
            ...fields,
            if (preparedLine != null) preparedLine,
          ],
        ),
      );
    }
    return TurnLayout(
      stage: stage,
      dock: isTerminal || step.main == null
          ? null
          : _NextStepButtons(
              step: step,
              labels: labels,
              // A session with no round yet is empty, and preparing one is
              // exactly what it waits for.
              enabled: interactive ||
                  (status == QueueManagerPanelStatus.empty &&
                      step.main == NextStepAction.prepareRound),
              onMain: () => _main(context, step, labels),
              onBeside: () => _beside(context, step, labels),
            ),
      children: [
        _StatusMessage(status: status, labels: labels),
        if (assignmentsNote != null) assignmentsNote,
        if (dueRange case final range?
            when !isTerminal && current != null && part != null)
          _DueAssignment(
            text: labels.assignmentOf(
                nameOrDeletedUser(current.studentName, rtl: rtl),
                SessionUiLabels.roundTypeLabel(part.wire, rtl)),
            range: range.text(rtl: rtl),
          ),
        if (queue != null)
          // Wraps at large text so the menu never pushes the title off screen.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Text(labels.title,
                  style: Theme.of(context).textTheme.titleMedium),
              if (!isTerminal)
                _ManageRound(
                  queue: queue,
                  labels: labels,
                  enabled: interactive,
                  chosenName: step.main == NextStepAction.start
                      ? nameOrDeletedUser(step.studentName, rtl: rtl)
                      : null,
                  onAdvance: onAdvance,
                  onMove: onMove,
                  onPrepare: onPrepare,
                  onReorder: onReorder,
                  onEditPolicy: onEditPolicy,
                  onFinishRound: () => _confirmFinish(context, labels),
                ),
            ],
          ),
        if (queue?.lifecycle == 'prepared' && preorder.isEmpty)
          Text(rtl
              ? 'لا يوجد طلاب في الجولة المحضّرة'
              : 'No students in the prepared round'),
        if (queue?.lifecycle == 'prepared')
          for (final student in preorder)
            OrderRow(
              key: Key('queuePrepared-${student.studentId}'),
              position: student.position,
              positionLabel: labels.entryLabel(student.position),
              name: student.studentName,
              isLast: student == preorder.last,
            ),
        for (final entry in entries)
          OrderRow(
            key: Key('queueEntry-${entry.id}'),
            position: entry.position,
            positionLabel: labels.entryLabel(entry.position),
            name: entry.studentName,
            isCurrent: entry.id == current?.id,
            status: entry.id == current?.id && entry.status == 'waiting'
                ? 'selected'
                : entry.status,
            isLast: entry == entries.last,
            under: switch (entry.grade) {
              null => null,
              final grade => Semantics(
                  container: true,
                  label: labels.grade(grade),
                  child: ExcludeSemantics(
                    child: Text(SessionUiLabels.gradeLabel(grade, rtl),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant)),
                  ),
                ),
            },
            // An erased student's turn is history and is never regraded.
            action: entry.status == 'completed' &&
                    entry.studentId != null &&
                    entry.studentId != currentUserId &&
                    onCorrect != null
                ? IconButton(
                    tooltip: labels.correct,
                    onPressed: isTerminal || queue?.lifecycle == 'finalized'
                        ? null
                        : () => onCorrect?.call(entry.id),
                    icon: const Icon(Icons.edit_outlined, size: 20),
                  )
                : null,
            below: entry.optOutRequest?.status == 'pending'
                ? _OptOutAnswer(
                    key: Key('queueOptOut-${entry.id}'),
                    studentName: nameOrDeletedUser(entry.studentName, rtl: rtl),
                    rtl: rtl,
                    onAnswer: interactive && !isAnsweringOptOut
                        ? (approve) => onAnswerOptOut(entry.id, approve)
                        : null,
                  )
                : null,
          ),
        if (preparedLine != null) preparedLine,
      ],
    );
  }

  void _main(BuildContext context, NextStep step, _QueueLabels labels) {
    switch (step.main) {
      case NextStepAction.prepareRound:
      case NextStepAction.prepareNewRound:
        onPrepare();
      case NextStepAction.next:
        onAdvance();
      case NextStepAction.start:
        onStart();
      case NextStepAction.finishRecitation:
        // Without a grade, only an assignment asks what was recited, also one
        // that may still arrive: a recorded range cannot be corrected.
        final mayHaveAssignment = isLoadingAssignments &&
            AssignmentPart.ofRound(queue?.roundType) != null;
        if (queue?.gradingRequired == true ||
            dueRange != null ||
            mayHaveAssignment) {
          onBeginGrading(step.entryId!);
        } else {
          onCompleteWithoutGrade(step.entryId!);
        }
      case NextStepAction.startRound:
        // Every turn has ended: nothing is lost, so nothing is asked.
        onFinishRound();
      case NextStepAction.skip ||
            NextStepAction.saveGrade ||
            NextStepAction.back ||
            null:
        break;
    }
  }

  Future<void> _beside(
      BuildContext context, NextStep step, _QueueLabels labels) async {
    if (step.beside != NextStepAction.skip) return;
    if (!step.skipNeedsConfirmation) {
      onSkip();
      return;
    }
    final name = nameOrDeletedUser(step.studentName, rtl: labels.rtl);
    final confirmed = await _confirm(
      context,
      title: labels.skipTitle(name),
      lines: [labels.skipBody(name)],
      action: labels.skip,
      destructive: true,
    );
    if (confirmed) onSkip();
  }

  Future<void> _confirmFinish(BuildContext context, _QueueLabels labels) async {
    final queue = this.queue;
    if (queue == null) return;
    final current = currentTurn(queue);
    final reciting = current?.status == 'reciting' ? current : null;
    final waiting = queue.entries
        .where((e) => e.status == 'waiting' && e.id != reciting?.id)
        .length;
    final next = queue.nextPrepared?.roundNumber;
    final action = labels.finishRound(queue.roundNumber, next);
    final confirmed = await _confirm(
      context,
      title: labels.finishTitle(queue.roundNumber),
      lines: [
        if (reciting != null)
          labels.recitingNow(
              nameOrDeletedUser(reciting.studentName, rtl: labels.rtl)),
        if (waiting > 0) labels.stillWaiting(waiting),
        if (reciting != null || waiting > 0)
          labels.unfinished(queue.policy.unfinishedFinalization),
        labels.gradesKept,
      ],
      action: action,
      destructive: true,
    );
    if (confirmed) onFinishRound();
  }

  Future<bool> _confirm(
    BuildContext context, {
    required String title,
    required List<String> lines,
    required String action,
    bool destructive = false,
  }) async {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final result = await showDialog<bool>(
      context: context,
      builder: (dialog) => Directionality(
        textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final line in lines)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(line),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () => Navigator.of(dialog).pop(false),
              child: Text(rtl ? SessionUiLabels.cancel : 'Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size(48, 48),
                backgroundColor:
                    destructive ? Theme.of(dialog).colorScheme.error : null,
                foregroundColor:
                    destructive ? Theme.of(dialog).colorScheme.onError : null,
              ),
              onPressed: () => Navigator.of(dialog).pop(true),
              child: Text(action),
            ),
          ],
        ),
      ),
    );
    return result ?? false;
  }
}

/// The main button for the moment, and the one beside it.
class _NextStepButtons extends StatelessWidget {
  const _NextStepButtons({
    required this.step,
    required this.labels,
    required this.enabled,
    required this.onMain,
    required this.onBeside,
  });

  final NextStep step;
  final _QueueLabels labels;
  final bool enabled;
  final VoidCallback onMain;
  final VoidCallback onBeside;

  @override
  Widget build(BuildContext context) {
    final main = step.main;
    if (main == null) return const SizedBox.shrink();
    final mainButton = FilledButton(
      key: const Key('queueNextStep'),
      style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
      onPressed: enabled && step.mainEnabled ? onMain : null,
      child: Text(labels.action(main, step), textAlign: TextAlign.center),
    );
    return DockButtons(
      main: mainButton,
      beside: switch (step.beside) {
        null => null,
        final beside => OutlinedButton(
            key: const Key('queueBesideStep'),
            style: OutlinedButton.styleFrom(
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(horizontal: 12)),
            onPressed: enabled ? onBeside : null,
            child:
                Text(labels.action(beside, step), textAlign: TextAlign.center),
          ),
      },
    );
  }
}

/// Everything that changes the round but is not the next step, in one small
/// menu. Each item names the round it changes (FR-011).
class _ManageRound extends StatelessWidget {
  const _ManageRound({
    required this.queue,
    required this.labels,
    required this.enabled,
    required this.chosenName,
    required this.onAdvance,
    required this.onMove,
    required this.onPrepare,
    required this.onReorder,
    required this.onEditPolicy,
    required this.onFinishRound,
  });

  final QueueState? queue;
  final _QueueLabels labels;
  final bool enabled;

  /// The chosen student who has not started, if any.
  final String? chosenName;
  final VoidCallback onAdvance;
  final VoidCallback onMove;
  final VoidCallback onPrepare;
  final ValueChanged<QueueReorderTarget> onReorder;
  final VoidCallback onEditPolicy;
  final VoidCallback onFinishRound;

  @override
  Widget build(BuildContext context) {
    final queue = this.queue;
    final active = queue?.lifecycle == 'active';
    final next = queue?.nextPrepared;
    final QueueReorderTarget? reorder = switch (queue) {
      QueueState(lifecycle: 'prepared', preorder: final p) when p.length > 1 =>
        (
          roundId: null,
          roundNumber: queue.roundNumber,
          version: queue.version,
          preorder: p,
        ),
      _ when next != null && next.preorder.length > 1 => (
          roundId: next.roundId,
          roundNumber: next.roundNumber,
          version: next.version,
          preorder: next.preorder,
        ),
      _ => null,
    };
    final latest = [
      queue?.roundNumber ?? 0,
      next?.roundNumber ?? 0,
    ].reduce((a, b) => a > b ? a : b);
    return PopupMenuButton<VoidCallback>(
      key: const Key('queueManageRound'),
      enabled: enabled,
      tooltip: labels.manageRound,
      onSelected: (action) => action(),
      itemBuilder: (_) => [
        if (chosenName case final name?)
          PopupMenuItem(
              value: onAdvance,
              child: _MenuLines(labels.chooseNext, labels.keepsTurn(name))),
        if (active && queue!.entries.length > 1)
          PopupMenuItem(
              value: onMove, child: Text(labels.moveIn(queue.roundNumber))),
        if (reorder != null)
          PopupMenuItem(
            value: () => onReorder(reorder),
            child: Text(labels.reorderRound(reorder.roundNumber)),
          ),
        PopupMenuItem(
            value: onPrepare,
            child: _MenuLines(
                labels.prepareNumbered(latest + 1),
                next == null
                    ? null
                    : labels.readyRound(next.roundNumber, next.range))),
        // A finished round's policy no longer changes anything.
        if (queue != null &&
            queue.isKnownStage &&
            queue.lifecycle != 'finalized')
          PopupMenuItem(value: onEditPolicy, child: Text(labels.policy)),
        if (active)
          PopupMenuItem(
            value: onFinishRound,
            child: Text(
              labels.finishRound(queue!.roundNumber, next?.roundNumber),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
      ],
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Text(labels.manageRound,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: enabled
                        ? Theme.of(context).colorScheme.primary
                        : Theme.of(context).disabledColor)),
          ),
        ),
      ),
    );
  }
}

/// A menu item, with what it means in a smaller line under it.
class _MenuLines extends StatelessWidget {
  const _MenuLines(this.title, this.detail);

  final String title;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title),
          if (detail case final detail?)
            Text(detail,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}

/// What the current student prepared for this round.
class _DueAssignment extends StatelessWidget {
  const _DueAssignment({required this.text, required this.range});

  final String text;
  final String range;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = theme.colorScheme.onSecondaryContainer;
    return MergeSemantics(
      child: Container(
        key: const Key('queueDueAssignment'),
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: theme.colorScheme.secondaryContainer,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(text,
                style: theme.textTheme.titleMedium?.copyWith(color: ink)),
            Text(range,
                style: theme.textTheme.bodyMedium?.copyWith(color: ink)),
          ],
        ),
      ),
    );
  }
}

/// Says that the turn goes on without the student's assignment.
class _AssignmentsFailed extends StatelessWidget {
  const _AssignmentsFailed({required this.onRetry, required this.rtl});

  final VoidCallback onRetry;
  final bool rtl;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Semantics(
              container: true,
              liveRegion: true,
              child: Text(rtl
                  ? 'تعذر تحميل واجب الطالب، لذلك يظهر نطاق الجولة.'
                  : "Could not load the student's assignment, so the round's "
                      'range is used.'),
            ),
            TextButton(
              key: const Key('queueRetryAssignments'),
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: onRetry,
              child: Text(rtl ? SessionUiLabels.retry : 'Retry'),
            ),
          ],
        ),
      );
}

class _StatusMessage extends StatelessWidget {
  const _StatusMessage({required this.status, required this.labels});

  final QueueManagerPanelStatus status;
  final _QueueLabels labels;

  @override
  Widget build(BuildContext context) {
    final message = switch (status) {
      QueueManagerPanelStatus.loading => labels.loading,
      // The circle says that no round has started.
      QueueManagerPanelStatus.empty => null,
      // The room's own notice says it.
      QueueManagerPanelStatus.reconnecting => null,
      QueueManagerPanelStatus.recoverableError => labels.recoverableError,
      QueueManagerPanelStatus.terminal => labels.terminal,
      QueueManagerPanelStatus.ready => null,
    };
    if (message == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        message,
        style: status == QueueManagerPanelStatus.recoverableError
            ? TextStyle(color: Theme.of(context).colorScheme.error)
            : null,
      ),
    );
  }
}

/// A student's request to skip the turn, with the manager's two answers.
class _OptOutAnswer extends StatelessWidget {
  const _OptOutAnswer({
    super.key,
    required this.studentName,
    required this.rtl,
    required this.onAnswer,
  });

  final String studentName;
  final bool rtl;

  /// Null while no answer can be sent.
  final ValueChanged<bool>? onAnswer;

  Widget _button(String label, String spoken, bool approve) {
    final onPressed = onAnswer == null ? null : () => onAnswer!(approve);
    const style =
        ButtonStyle(minimumSize: WidgetStatePropertyAll(Size(48, 48)));
    final text =
        Text(label, semanticsLabel: spoken, textAlign: TextAlign.center);
    return approve
        ? FilledButton(style: style, onPressed: onPressed, child: text)
        : OutlinedButton(style: style, onPressed: onPressed, child: text);
  }

  @override
  Widget build(BuildContext context) {
    final asked = SessionUiLabels.optOutAsked(rtl);
    return Padding(
      // Under the name, past the place's circle.
      padding: EdgeInsetsDirectional.only(
          start: roomUsesLargeText(context) ? 0 : 40, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            container: true,
            liveRegion: true,
            label: '$studentName: $asked',
            child: ExcludeSemantics(
              child: Text(asked,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant)),
            ),
          ),
          const SizedBox(height: 4),
          Wrap(spacing: 8, runSpacing: 8, children: [
            _button(SessionUiLabels.optOutAccept(rtl),
                SessionUiLabels.optOutAcceptNamed(studentName, rtl), true),
            _button(SessionUiLabels.optOutKeep(rtl),
                SessionUiLabels.optOutKeepNamed(studentName, rtl), false),
          ]),
        ],
      ),
    );
  }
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
  String get correct => rtl ? 'تصحيح التقييم' : 'Correct grade';
  String get policy => rtl ? SessionUiLabels.queuePolicy : 'Queue settings';
  String get manageRound => rtl ? 'إدارة الجولة' : 'Manage round';
  String get chooseNext =>
      rtl ? 'اختيار الطالب التالي' : 'Choose the next student';
  String keepsTurn(String name) =>
      rtl ? 'يبقى دور $name محفوظًا' : '$name keeps their turn';
  String readyRound(int number, RecitationRange range) => rtl
      ? 'الجولة $number جاهزة: ${range.text(rtl: true)}'
      : 'Round $number is ready: ${range.text(rtl: false)}';
  String assignmentOf(String name, String part) =>
      rtl ? 'واجب $name: $part' : "$name's assignment: $part";
  String get skip => rtl ? 'تخطي' : 'Skip';
  String get gradesKept => rtl
      ? 'التقييمات محفوظة، ولا يمكن التراجع عن هذا.'
      : 'Grades are kept, and this cannot be undone.';

  String action(NextStepAction action, NextStep step) {
    final name = nameOrDeletedUser(step.studentName, rtl: rtl);
    return switch (action) {
      NextStepAction.prepareRound => rtl ? 'إعداد جولة' : 'Prepare a round',
      NextStepAction.next => rtl ? 'التالي: $name' : 'Next: $name',
      NextStepAction.start =>
        rtl ? SessionUiLabels.startRecitation : 'Start recitation',
      NextStepAction.finishRecitation =>
        rtl ? 'إنهاء التلاوة' : 'Finish recitation',
      NextStepAction.skip => skip,
      NextStepAction.saveGrade => rtl ? 'حفظ التقييم' : 'Save grade',
      NextStepAction.back => rtl ? 'رجوع' : 'Back',
      NextStepAction.startRound => rtl
          ? 'بدء الجولة ${step.roundNumber}'
          : 'Start round ${step.roundNumber}',
      NextStepAction.prepareNewRound =>
        rtl ? 'إعداد جولة جديدة' : 'Prepare a new round',
    };
  }

  String prepareNumbered(int number) =>
      rtl ? 'إعداد الجولة $number' : 'Prepare round $number';
  String moveIn(int number) =>
      rtl ? 'نقل طالب في الجولة $number' : 'Move a student in round $number';
  String reorderRound(int number) =>
      rtl ? 'تغيير ترتيب الجولة $number' : 'Change the order of round $number';

  String finishRound(int number, int? next) => switch ((rtl, next)) {
        (true, null) => 'إنهاء الجولة $number',
        (true, final n?) => 'إنهاء الجولة $number وبدء الجولة $n',
        (false, null) => 'Finish round $number',
        (false, final n?) => 'Finish round $number and start round $n',
      };
  String finishTitle(int number) =>
      rtl ? 'إنهاء الجولة $number؟' : 'Finish round $number?';
  String recitingNow(String name) =>
      rtl ? '$name يتلو الآن.' : '$name is reciting now.';
  String stillWaiting(int count) =>
      rtl ? 'عدد من ينتظرون دورهم: $count' : 'Still waiting: $count';

  /// The real result under the session's policy, not a fixed sentence.
  String unfinished(String policy) => switch (policy) {
        'preserve_last_state' => rtl
            ? 'الأدوار التي لم تكتمل تبقى كما هي.'
            : 'Unfinished turns stay as they are.',
        'mark_unfinished_skipped' => rtl
            ? 'الأدوار التي لم تكتمل ستُسجَّل كمتخطاة.'
            : 'Unfinished turns will be marked as skipped.',
        _ => rtl
            ? 'الأدوار التي لم تكتمل تتبع إعدادات الجلسة.'
            : 'Unfinished turns follow the settings of the session.',
      };

  String skipTitle(String name) =>
      rtl ? 'تخطي دور $name؟' : "Skip $name's turn?";
  String skipBody(String name) => rtl
      ? 'بدأ $name التلاوة. لن يُسجَّل تقييم ولا تلاوة.'
      : '$name has started reciting. No grade or recitation will be recorded.';
  String entryLabel(int position) =>
      rtl ? 'الموضع $position' : 'Position $position';

  String grade(String value) => rtl
      ? 'التقييم ${SessionUiLabels.gradeLabel(value, true)}'
      : 'Grade ${SessionUiLabels.gradeLabel(value, false)}';
}
