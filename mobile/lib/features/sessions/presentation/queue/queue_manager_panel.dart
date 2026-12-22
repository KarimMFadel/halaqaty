import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/core/deleted_user.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/features/sessions/data/queue_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/queue/queue_grading_panel.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room/next_step.dart';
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

/// The teacher's view of the round: who is where, one main button for the
/// moment with at most one beside it, and the rest under Manage round
/// (F-020 story 3).
class QueueManagerPanel extends StatelessWidget {
  const QueueManagerPanel({
    super.key,
    required this.queue,
    required this.status,
    this.currentUserId,
    this.gradingEntryId,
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

  /// Nobody grades their own recitation, for example after a change of role.
  final String? currentUserId;

  /// The reciting turn whose grade is open in place.
  final String? gradingEntryId;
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
    final current = _current(entries);
    final pendingRequests =
        entries.where((e) => e.optOutRequest?.status == 'pending').length;
    final grading = step.main == NextStepAction.saveGrade
        ? entries.where((e) => e.id == step.entryId).firstOrNull
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Wraps at large text so the menu never pushes the title off screen.
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Text(labels.title, style: Theme.of(context).textTheme.titleMedium),
            if (!isTerminal)
              _ManageRound(
                queue: queue,
                labels: labels,
                enabled: interactive,
                chosenNotStarted: step.main == NextStepAction.start,
                onAdvance: onAdvance,
                onMove: onMove,
                onPrepare: onPrepare,
                onReorder: onReorder,
                onEditPolicy: onEditPolicy,
                onFinishRound: () => _confirmFinish(context, labels),
              ),
          ],
        ),
        if (queue != null) ...[
          const SizedBox(height: 4),
          Semantics(
            container: true,
            label: labels.roundSummary(queue),
            child: ExcludeSemantics(
              child: Text(
                labels.roundSummary(queue),
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ),
          ),
        ],
        const SizedBox(height: 8),
        _StatusMessage(status: status, labels: labels),
        if (queue?.lifecycle == 'prepared' && preorder.isEmpty)
          Text(rtl
              ? 'لا يوجد طلاب في الجولة المحضّرة'
              : 'No students in the prepared round'),
        if (queue?.lifecycle == 'prepared')
          for (final student in preorder)
            Text.rich(
              TextSpan(children: [
                TextSpan(
                  text: '${student.position}. ',
                  style: Theme.of(context).brightness == Brightness.dark
                      ? TextStyle(color: Theme.of(context).colorScheme.primary)
                      : null,
                ),
                TextSpan(text: student.studentName),
              ]),
              key: Key('queuePrepared-${student.studentId}'),
            ),
        if (current != null) ...[
          const SizedBox(height: 8),
          Semantics(
            container: true,
            liveRegion: true,
            label: labels.turnAnnouncement(
                nameOrDeletedUser(current.studentName, rtl: rtl)),
            child: ExcludeSemantics(
              child: Text(
                labels.turnAnnouncement(
                    nameOrDeletedUser(current.studentName, rtl: rtl)),
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
          ),
        ],
        if (entries.isNotEmpty) ...[
          const SizedBox(height: 8),
          for (final entry in entries) ...[
            _EntryRow(
              entry: entry,
              labels: labels,
              rtl: rtl,
              canCorrect: entry.status == 'completed' &&
                  entry.studentId != null &&
                  entry.studentId != currentUserId &&
                  onCorrect != null,
              onCorrect: isTerminal || queue?.lifecycle == 'finalized'
                  ? null
                  : () => onCorrect?.call(entry.id),
            ),
            if (entry.optOutRequest?.status == 'pending')
              _OptOutAnswer(
                key: Key('queueOptOut-${entry.id}'),
                studentName: nameOrDeletedUser(entry.studentName, rtl: rtl),
                rtl: rtl,
                onAnswer: interactive && !isAnsweringOptOut
                    ? (approve) => onAnswerOptOut(entry.id, approve)
                    : null,
              ),
          ],
        ],
        if (queue?.nextPrepared case final prepared?) ...[
          const SizedBox(height: 8),
          Text(SessionUiLabels.roundPrepared(prepared.roundNumber, rtl),
              key: const Key('queueNextPrepared')),
        ],
        if (step.waitingForStudents && queue != null) ...[
          const SizedBox(height: 8),
          Text(labels.waitingForStudents(queue.roundNumber)),
        ],
        if (!isTerminal) ...[
          if (pendingRequests > 0) ...[
            const SizedBox(height: 8),
            // Waits visibly and never interrupts a grade (edge case).
            Semantics(
              container: true,
              liveRegion: true,
              child: Text(labels.pendingRequests(pendingRequests),
                  key: const Key('queuePendingRequests'),
                  style: Theme.of(context).textTheme.bodyMedium),
            ),
          ],
          const SizedBox(height: 8),
          if (grading != null && queue != null)
            QueueGradingPanel(
              key: ValueKey('grading-${grading.id}'),
              entry: grading,
              assignedRange: queue.range,
              gradingRequired: queue.gradingRequired,
              lifecycle: queue.lifecycle,
              enabled: interactive,
              onComplete: (grade, notes, range) =>
                  onSaveGrade(grading.id, grade, notes, range),
              onCorrect: (_, __, ___) {},
              onBack: onCancelGrading,
            )
          else
            _NextStepButtons(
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
        ],
      ],
    );
  }

  QueueEntry? _current(List<QueueEntry> entries) {
    for (final entry in entries) {
      if (entry.status == 'reciting') return entry;
    }
    for (final entry in entries) {
      if (entry.id == queue?.selectedEntryId && entry.status == 'waiting') {
        return entry;
      }
    }
    return null;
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
        if (queue?.gradingRequired == true) {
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
    final current = _current(queue.entries);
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

class _EntryRow extends StatelessWidget {
  const _EntryRow({
    required this.entry,
    required this.labels,
    required this.rtl,
    required this.canCorrect,
    required this.onCorrect,
  });

  final QueueEntry entry;
  final _QueueLabels labels;
  final bool rtl;
  final bool canCorrect;

  /// Null while the round is closed.
  final VoidCallback? onCorrect;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          Semantics(
            container: true,
            label: labels.entryLabel(entry.position),
            child: ExcludeSemantics(
              child: Text('${entry.position}. ',
                  style: Theme.of(context).brightness == Brightness.dark
                      ? TextStyle(color: Theme.of(context).colorScheme.primary)
                      : null),
            ),
          ),
          PersonNameText(entry.studentName),
          if (entry.grade != null)
            Semantics(
              container: true,
              label: labels.grade(entry.grade!),
              child: ExcludeSemantics(
                  child: Text(SessionUiLabels.gradeLabel(entry.grade!, rtl))),
            ),
          // An erased student's turn is history and is never regraded.
          if (canCorrect)
            IconButton(
              tooltip: labels.correct,
              onPressed: onCorrect,
              icon: const Icon(Icons.edit_outlined),
            ),
          Semantics(
            container: true,
            label: labels.entryStatus(entry.status),
            child: ExcludeSemantics(
              child: Text(labels.entryStatus(entry.status)),
            ),
          ),
        ],
      ),
    );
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
    final beside = step.beside;
    if (beside == null) return mainButton;
    final besideButton = OutlinedButton(
      key: const Key('queueBesideStep'),
      style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
      onPressed: enabled ? onBeside : null,
      child: Text(labels.action(beside, step), textAlign: TextAlign.center),
    );
    // Large text needs the whole row for each button.
    if (MediaQuery.textScalerOf(context).scale(1) >= 1.5) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [mainButton, const SizedBox(height: 8), besideButton],
      );
    }
    return Row(
      children: [
        Expanded(flex: 2, child: mainButton),
        const SizedBox(width: 8),
        Expanded(child: besideButton),
      ],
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
    required this.chosenNotStarted,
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
  final bool chosenNotStarted;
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
        if (chosenNotStarted)
          PopupMenuItem(value: onAdvance, child: Text(labels.chooseNext)),
        if (active && queue!.entries.length > 1)
          PopupMenuItem(
              value: onMove, child: Text(labels.moveIn(queue.roundNumber))),
        if (reorder != null)
          PopupMenuItem(
            value: () => onReorder(reorder),
            child: Text(labels.reorderRound(reorder.roundNumber)),
          ),
        PopupMenuItem(
            value: onPrepare, child: Text(labels.prepareNumbered(latest + 1))),
        // A finished round's policy no longer changes anything.
        if (queue != null && queue.lifecycle != 'finalized')
          PopupMenuItem(value: onEditPolicy, child: Text(labels.policy)),
        if (active)
          PopupMenuItem(
            value: onFinishRound,
            child: Text(
              labels.finishRound(queue!.roundNumber, null),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
      ],
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(labels.manageRound,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: enabled
                            ? Theme.of(context).colorScheme.primary
                            : Theme.of(context).disabledColor)),
              ),
              const Icon(Icons.arrow_drop_down),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusMessage extends StatelessWidget {
  const _StatusMessage({required this.status, required this.labels});

  final QueueManagerPanelStatus status;
  final _QueueLabels labels;

  @override
  Widget build(BuildContext context) {
    final message = switch (status) {
      QueueManagerPanelStatus.loading => labels.loading,
      QueueManagerPanelStatus.empty => labels.empty,
      QueueManagerPanelStatus.reconnecting => labels.reconnecting,
      QueueManagerPanelStatus.recoverableError => labels.recoverableError,
      QueueManagerPanelStatus.terminal => labels.terminal,
      QueueManagerPanelStatus.ready => null,
    };
    if (message == null) return const SizedBox.shrink();
    return Text(
      message,
      style: status == QueueManagerPanelStatus.recoverableError
          ? TextStyle(color: Theme.of(context).colorScheme.error)
          : null,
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

  Widget _button(String label, String spoken, bool approve) => OutlinedButton(
        style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
        onPressed: onAnswer == null ? null : () => onAnswer!(approve),
        child: Text(label, semanticsLabel: spoken),
      );

  @override
  Widget build(BuildContext context) {
    final asked = SessionUiLabels.optOutAsked(rtl);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            container: true,
            liveRegion: true,
            label: '$studentName: $asked',
            child: ExcludeSemantics(
              child: Text(asked, style: Theme.of(context).textTheme.bodyMedium),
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

  String get title => rtl ? SessionUiLabels.queueTitle : 'Recitation queue';
  String get loading => rtl ? SessionUiLabels.queueLoading : 'Loading queue...';
  String get empty => rtl ? SessionUiLabels.queueEmpty : 'No recitation round';
  String get reconnecting =>
      rtl ? SessionUiLabels.queueReconnecting : 'Reconnecting to queue...';
  String get recoverableError =>
      rtl ? SessionUiLabels.queueUpdateFailed : 'Unable to update queue';
  String get terminal =>
      rtl ? SessionUiLabels.queueEnded : 'Recitation round ended';
  String get correct => rtl ? 'تصحيح التقييم' : 'Correct grade';
  String get policy => rtl ? SessionUiLabels.queuePolicy : 'Queue policy';
  String get manageRound => rtl ? 'إدارة الجولة' : 'Manage round';
  String get chooseNext =>
      rtl ? 'اختيار الطالب التالي' : 'Choose the next student';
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
        _ => rtl
            ? 'الأدوار التي لم تكتمل ستُسجَّل كمتخطاة.'
            : 'Unfinished turns will be marked as skipped.',
      };

  String skipTitle(String name) =>
      rtl ? 'تخطي دور $name؟' : "Skip $name's turn?";
  String skipBody(String name) => rtl
      ? 'بدأ $name التلاوة. لن يُسجَّل تقييم ولا تلاوة.'
      : '$name has started reciting. No grade or recitation will be recorded.';
  String pendingRequests(int count) => rtl
      ? 'طلبات تخطٍّ بانتظار الرد: $count'
      : 'Skip requests waiting: $count';
  String waitingForStudents(int number) => rtl
      ? 'بانتظار انضمام الطلاب إلى الجولة $number'
      : 'Waiting for students to join round $number';

  String roundTypeName(String value) =>
      SessionUiLabels.roundTypeLabel(value, rtl);

  String roundSummary(QueueState queue) => [
        rtl ? 'الجولة ${queue.roundNumber}' : 'Round ${queue.roundNumber}',
        roundTypeName(queue.roundType),
        queue.range.text(rtl: rtl),
      ].join(' · ');

  String entryLabel(int position) =>
      rtl ? 'الموضع $position' : 'Position $position';

  String entryStatus(String status) => SessionUiLabels.entryStatus(status, rtl);

  String grade(String value) => rtl
      ? 'التقييم ${SessionUiLabels.gradeLabel(value, true)}'
      : 'Grade ${SessionUiLabels.gradeLabel(value, false)}';

  String turnAnnouncement(String studentName) => rtl
      ? 'دور التلاوة الحالي: $studentName'
      : 'Current recitation turn: $studentName';
}
