import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/progress/application/next_assignment_controller.dart';
import 'package:halaqaty_mobile/features/progress/application/next_assignment_providers.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_load_controller.dart';
import 'package:halaqaty_mobile/features/progress/domain/next_assignment.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_models.dart';
import 'package:halaqaty_mobile/features/progress/presentation/next_assignment_editor.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';
import 'package:halaqaty_mobile/features/sessions/application/queue_controller.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room/turn_layout.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

/// Offers to set what the student prepares for next time, right after their
/// turn (F-021 story 4). The turn is already saved, whatever happens here.
class NextAssignmentStep extends ConsumerStatefulWidget {
  const NextAssignmentStep({
    super.key,
    required this.turn,
    required this.circleId,
    required this.onClose,
  });

  final CompletedTurn turn;
  final String circleId;
  final VoidCallback onClose;

  @override
  ConsumerState<NextAssignmentStep> createState() => _NextAssignmentStepState();
}

class _NextAssignmentStepState extends ConsumerState<NextAssignmentStep> {
  /// Whether the student's parts were shown.
  bool _isStarted = false;

  StudentInCircle get _student =>
      (circleId: widget.circleId, studentId: widget.turn.studentId);

  @override
  void initState() {
    super.initState();
    // The parts may have arrived before this step was built.
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  /// Fills in the rest of the part just recited, once. Closes for a person who
  /// is not a current student, or staff who may no longer set anything.
  void _start() {
    if (!mounted || _isStarted) return;
    final state = ref.read(circleAssignmentsProvider(widget.circleId));
    final students = state.pages.lastOrNull;
    if (students == null && state.failure != ProgressFailure.unavailable) {
      return;
    }
    final open = students?[widget.turn.studentId];
    if (open == null) return widget.onClose();
    setState(() => _isStarted = true);
    final part = AssignmentPart.ofRound(widget.turn.roundType);
    final rest = open[part]?.rest;
    if (part == null || rest == null) return;
    ref.read(nextAssignmentProvider(_student).notifier).set(part, rest);
  }

  void _closeWhenSaved(NextAssignmentDraft draft, ProgressLabels labels) {
    if (!draft.isSaved) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(labels.text('حُفظ الواجب', 'Assignment saved')),
        ),
      );
    widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    final labels = watchMyProgressLabels(context, ref);
    final theme = Theme.of(context);
    final circle = circleAssignmentsProvider(widget.circleId);
    final state = ref.watch(circle);
    // Kept while the parts load again, so no choice is lost.
    final draft = ref.watch(nextAssignmentProvider(_student));
    ref
      ..listen(circle, (_, __) => _start())
      ..listen(
        nextAssignmentProvider(_student),
        (_, draft) => _closeWhenSaved(draft, labels),
      );
    final open = state.pages.lastOrNull?[widget.turn.studentId];
    final name = labels.person(widget.turn.studentName);
    return TurnLayout(
      stage: const SizedBox.shrink(),
      dock: DockButtons(
        main: open == null
            ? FilledButton(
                key: const Key('assignmentSave'),
                onPressed: null,
                child: Text(
                  labels.text('حفظ الواجب', 'Save assignment'),
                  textAlign: TextAlign.center,
                ),
              )
            : AssignmentSaveButton(student: _student, labels: labels),
        beside: OutlinedButton(
          key: const Key('assignmentNotNow'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(48, 48),
            padding: const EdgeInsets.symmetric(horizontal: 12),
          ),
          // A save on its way would change something after all.
          onPressed: draft.isSending ? null : widget.onClose,
          child: Text(
            labels.text(SessionUiLabels.notNow, 'Not now'),
            textAlign: TextAlign.center,
          ),
        ),
      ),
      children: [
        Semantics(
          container: true,
          liveRegion: true,
          child: Row(
            spacing: 8,
            children: [
              Icon(
                Icons.check,
                size: 20,
                applyTextScaling: true,
                color: theme.colorScheme.primary,
              ),
              Expanded(
                child: Text(
                  _saved(labels, name),
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(
          labels.text('واجب $name للمرة القادمة', "$name's next assignment"),
          style: theme.textTheme.titleMedium,
        ),
        ProgressNote(
          labels.text(
            'اختياري، ويبدأ من الجلسة القادمة. لا يراه غيره من الطلاب.',
            'Optional. It starts from the next session. Other students do not see it.',
          ),
        ),
        const SizedBox(height: 12),
        if (open != null)
          AssignmentParts(student: _student, open: open, labels: labels)
        else if (_isStarted)
          Semantics(
            liveRegion: true,
            child: ProgressNote(
              labels.text(
                'لم يُحفظ الواجب. لا يمكنك الآن تحديد واجب لهذا الطالب.',
                'The assignment was not saved. You cannot set one for this student now.',
              ),
            ),
          )
        else if (state.failure != null)
          ProgressRefreshFailed(
            message: labels.text(
              'تعذر تحميل واجب المرة القادمة.',
              'Could not load the next assignment.',
            ),
            labels: labels,
            onRetry: ref.read(circle.notifier).load,
          )
        else
          const LinearProgressIndicator(),
      ],
    );
  }

  String _saved(ProgressLabels labels, String name) =>
      switch (widget.turn.grade) {
        null => labels.text('سُجلت تلاوة $name', "$name's recitation is saved"),
        final grade => labels.text(
            'حُفظ تقييم $name: ${SessionUiLabels.gradeLabel(grade, true)}',
            "$name's grade is saved: ${SessionUiLabels.gradeLabel(grade, false)}",
          ),
      };
}
