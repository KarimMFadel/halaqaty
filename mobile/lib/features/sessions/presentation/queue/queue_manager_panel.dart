import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/core/deleted_user.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/features/sessions/data/queue_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

enum QueueManagerPanelStatus {
  loading,
  empty,
  reconnecting,
  recoverableError,
  terminal,
  ready,
}

/// Queue actions eligible to be the dominant filled button.
enum _DominantAction { prepare, advance, start, complete }

class QueueManagerPanel extends StatelessWidget {
  const QueueManagerPanel({
    super.key,
    required this.queue,
    required this.status,
    this.currentUserId,
    required this.onPrepare,
    required this.onReorder,
    required this.onMove,
    required this.onAdvance,
    required this.onStart,
    required this.onSkip,
    this.onComplete,
    this.onCorrect,
    required this.onReset,
    required this.onEditPolicy,
    required this.onAnswerOptOut,
    this.isAnsweringOptOut = false,
  });

  final QueueState? queue;
  final QueueManagerPanelStatus status;

  /// Nobody grades their own recitation, for example after a change of role.
  final String? currentUserId;
  final VoidCallback onPrepare;
  final VoidCallback onReorder;
  final VoidCallback onMove;
  final VoidCallback onAdvance;
  final VoidCallback onStart;
  final VoidCallback onSkip;
  final VoidCallback? onComplete;
  final ValueChanged<String>? onCorrect;
  final VoidCallback onReset;
  final VoidCallback onEditPolicy;

  /// Accepts the opt-out request on an entry, or keeps the turn.
  final void Function(String entryId, bool approve) onAnswerOptOut;
  final bool isAnsweringOptOut;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final labels = _QueueLabels(rtl);
    final isTerminal = status == QueueManagerPanelStatus.terminal ||
        queue?.lifecycle == 'finalized';
    final entries = queue?.entries ?? const <QueueEntry>[];
    final preorder = List<QueuePreorderItem>.of(
        queue?.preorder ?? const <QueuePreorderItem>[])
      ..sort((a, b) => a.position.compareTo(b.position));
    final selected = _selectedEntry(entries);
    final dominant = _dominantAction(entries, selected);
    final gradesSelf = queue?.gradingRequired == true &&
        selected != null &&
        selected.studentId == currentUserId;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(labels.title, style: Theme.of(context).textTheme.titleMedium),
        if (queue case final activeQueue?) ...[
          const SizedBox(height: 4),
          Semantics(
            container: true,
            label: labels.roundSummary(activeQueue),
            child: ExcludeSemantics(
              child: Text(
                labels.roundSummary(activeQueue),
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
        if (selected != null) ...[
          const SizedBox(height: 8),
          Semantics(
            container: true,
            liveRegion: true,
            label: labels.turnAnnouncement(
                nameOrDeletedUser(selected.studentName, rtl: rtl)),
            child: ExcludeSemantics(
              child: Text(
                labels.turnAnnouncement(
                    nameOrDeletedUser(selected.studentName, rtl: rtl)),
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
          ),
        ],
        if (entries.isNotEmpty) ...[
          const SizedBox(height: 8),
          for (final entry in entries) ...[
            Padding(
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
                              ? TextStyle(
                                  color: Theme.of(context).colorScheme.primary)
                              : null),
                    ),
                  ),
                  PersonNameText(entry.studentName),
                  if (entry.grade != null)
                    Semantics(
                      container: true,
                      label: labels.grade(entry.grade!),
                      child: ExcludeSemantics(
                          child: Text(
                              SessionUiLabels.gradeLabel(entry.grade!, rtl))),
                    ),
                  // An erased student's turn is history and is never regraded.
                  if (entry.status == 'completed' &&
                      entry.studentId != null &&
                      entry.studentId != currentUserId &&
                      onCorrect != null)
                    IconButton(
                      tooltip: labels.correct,
                      onPressed: isTerminal ? null : () => onCorrect!(entry.id),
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
            ),
            if (entry.optOutRequest?.status == 'pending')
              _OptOutAnswer(
                key: Key('queueOptOut-${entry.id}'),
                studentName: nameOrDeletedUser(entry.studentName, rtl: rtl),
                rtl: rtl,
                onAnswer: status == QueueManagerPanelStatus.ready &&
                        !isAnsweringOptOut
                    ? (approve) => onAnswerOptOut(entry.id, approve)
                    : null,
              ),
          ],
        ],
        const SizedBox(height: 8),
        _ActionGrid(actions: [
          _QueueAction(
            label: labels.prepare,
            filled: dominant == _DominantAction.prepare,
            onPressed: isTerminal ? null : onPrepare,
          ),
          _QueueAction(
            label: labels.reorder,
            onPressed: isTerminal ||
                    queue?.lifecycle != 'prepared' ||
                    (queue?.preorder.length ?? 0) < 2
                ? null
                : onReorder,
          ),
          _QueueAction(
            label: labels.move,
            onPressed: isTerminal ? null : onMove,
          ),
          _QueueAction(
            label: labels.advance,
            filled: dominant == _DominantAction.advance,
            onPressed: isTerminal ? null : onAdvance,
          ),
          _QueueAction(
            label: labels.start,
            filled: dominant == _DominantAction.start,
            onPressed: isTerminal ? null : onStart,
          ),
          _QueueAction(
            label: labels.skip,
            onPressed: isTerminal ? null : onSkip,
          ),
          _QueueAction(
            label: labels.complete,
            filled: dominant == _DominantAction.complete,
            onPressed: isTerminal || gradesSelf ? null : onComplete,
          ),
          _QueueAction(
            label: labels.reset,
            onPressed: isTerminal ? null : onReset,
          ),
          _QueueAction(
            label: labels.policy,
            onPressed: isTerminal ? null : onEditPolicy,
          ),
        ]),
      ],
    );
  }

  /// The contextually-next queue action is rendered as the dominant filled
  /// button; every other action stays secondary (US3).
  _DominantAction? _dominantAction(
    List<QueueEntry> entries,
    QueueEntry? selected,
  ) {
    if (status != QueueManagerPanelStatus.ready) return null;
    if (selected != null) {
      return selected.status == 'reciting'
          ? _DominantAction.complete
          : _DominantAction.start;
    }
    if (entries.isNotEmpty) return _DominantAction.advance;
    return _DominantAction.prepare;
  }

  QueueEntry? _selectedEntry(List<QueueEntry> entries) {
    final selectedId = queue?.selectedEntryId;
    if (selectedId == null) return null;
    for (final entry in entries) {
      if (entry.id == selectedId) return entry;
    }
    return null;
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

/// The next step on its own line, the rest in two even columns.
class _ActionGrid extends StatelessWidget {
  const _ActionGrid({required this.actions});

  final List<_QueueAction> actions;

  @override
  Widget build(BuildContext context) {
    final next = actions.where((a) => a.filled);
    final rest = actions.where((a) => !a.filled);
    // Large text needs the whole row for each action.
    final oneColumn = MediaQuery.textScalerOf(context).scale(1) >= 1.5;
    return LayoutBuilder(
      builder: (context, box) => Wrap(spacing: 8, runSpacing: 8, children: [
        for (final a in next) SizedBox(width: box.maxWidth, child: a),
        for (final a in rest)
          SizedBox(
              width: oneColumn ? box.maxWidth : (box.maxWidth - 8) / 2,
              child: a),
      ]),
    );
  }
}

class _QueueAction extends StatelessWidget {
  const _QueueAction({
    required this.label,
    required this.onPressed,
    this.filled = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool filled;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        child: filled
            ? FilledButton(
                onPressed: onPressed,
                child: Text(label),
              )
            : OutlinedButton(
                onPressed: onPressed,
                child: Text(label),
              ),
      );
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
  String get prepare => rtl ? SessionUiLabels.prepareRound : 'Prepare round';
  String get reorder => rtl ? SessionUiLabels.reorderQueue : 'Reorder queue';
  String get move => rtl ? SessionUiLabels.moveStudent : 'Move student';
  String get advance => rtl ? SessionUiLabels.selectNext : 'Select next';
  String get start =>
      rtl ? SessionUiLabels.startRecitation : 'Start recitation';
  String get skip => rtl ? SessionUiLabels.skipTurn : 'Skip turn';
  String get complete => rtl ? 'تسجيل الإتمام' : 'Complete turn';
  String get correct => rtl ? 'تصحيح التقييم' : 'Correct grade';
  String get reset => rtl ? SessionUiLabels.resetQueue : 'Reset round';
  String get policy => rtl ? SessionUiLabels.queuePolicy : 'Queue policy';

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
