import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/features/progress/application/next_assignment_controller.dart';
import 'package:halaqaty_mobile/features/progress/application/next_assignment_providers.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_load_controller.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';
import 'package:halaqaty_mobile/features/progress/domain/next_assignment.dart';
import 'package:halaqaty_mobile/features/progress/domain/next_place.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_models.dart';
import 'package:halaqaty_mobile/features/progress/presentation/next_assignment_card.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/recitation_range_fields.dart';

/// Where a circle's current staff set what a student prepares for next time.
/// Nothing shows for a reader who may not, or a person who is not a current
/// student.
class NextAssignmentEditor extends ConsumerWidget {
  const NextAssignmentEditor({
    super.key,
    required this.student,
    required this.labels,
  });

  final StudentInCircle student;
  final ProgressLabels labels;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final circle = circleAssignmentsProvider(student.circleId);
    final state = ref.watch(circle);
    final students = state.pages.lastOrNull;
    if (students == null) {
      return switch (state.failure) {
        null => _card(context, [const LinearProgressIndicator()]),
        ProgressFailure.unavailable => const SizedBox.shrink(),
        _ => ProgressRefreshFailed(
            message: labels.text('تعذر تحميل واجب المرة القادمة.',
                'Could not load the next assignment.'),
            labels: labels,
            onRetry: ref.read(circle.notifier).load,
          ),
      };
    }
    final open = students[student.studentId];
    if (open == null) return const SizedBox.shrink();
    return _card(context, [
      const Divider(height: 1),
      AssignmentParts(student: student, open: open, labels: labels),
      AssignmentSaveButton(student: student, labels: labels),
    ]);
  }

  Widget _card(BuildContext context, List<Widget> content) => ProgressCard(
        key: const Key('nextAssignmentEditor'),
        hasControls: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Text(labels.text('واجب المرة القادمة', 'Next assignment'),
                style: Theme.of(context).textTheme.titleMedium),
            ProgressNote(labels.text(
                'يحدده المعلم أو المشرف في أي وقت، ويبدأ من الجلسة القادمة.',
                'A teacher or supervisor sets it at any time. It starts from the next session.')),
            ...content,
          ],
        ),
      );
}

/// The three parts of [student]'s assignment and what became of the latest
/// save.
class AssignmentParts extends ConsumerWidget {
  const AssignmentParts({
    super.key,
    required this.student,
    required this.open,
    required this.labels,
  });

  final StudentInCircle student;

  /// What is stored.
  final OpenParts open;
  final ProgressLabels labels;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final draft = ref.watch(nextAssignmentProvider(student));
    final controller = ref.read(nextAssignmentProvider(student).notifier);
    // Asked for now, so that a picker opens at the right place at once.
    final sessions = ref.watch(sessionsProvider(sessionsOf(student)));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        for (final part in AssignmentPart.settable) ...[
          if (part != AssignmentPart.settable.first) const Divider(height: 1),
          _PartRow(
            part: part,
            open: open[part],
            draft: draft,
            controller: controller,
            labels: labels,
            opening: part == draft.opened
                ? _opening(ref, part, draft, sessions.pages)
                : null,
          ),
        ],
        if (open[AssignmentPart.unknown] case final part?) ...[
          const Divider(height: 1),
          AssignmentPartText(
            part: AssignmentPart.unknown,
            value: part.range.text(rtl: labels.rtl),
            labels: labels,
          ),
        ],
        if (draft.failure case final failure?)
          Semantics(
              liveRegion: true, child: ProgressNote(_failureMessage(failure))),
        if (draft.isSaved)
          Semantics(
            liveRegion: true,
            child: Row(
              spacing: 8,
              children: [
                Icon(Icons.check,
                    size: 20,
                    applyTextScaling: true,
                    color: theme.colorScheme.primary),
                Expanded(
                  child: Text(labels.text('حُفظ الواجب', 'Assignment saved'),
                      style: theme.textTheme.titleSmall
                          ?.copyWith(color: theme.colorScheme.primary)),
                ),
              ],
            ),
          ),
        if (draft.opened != null)
          ProgressNote(labels.text(
              'اختر النطاق المفتوح أو أغلقه قبل تغيير جزء آخر أو الحفظ.',
              'Use the open range or close it before you change another part or save.')),
      ],
    );
  }

  /// Where the picker of [part] starts: at what is set or left of it, or after
  /// what the student recited last in this circle.
  RecitationRange _opening(
    WidgetRef ref,
    AssignmentPart part,
    NextAssignmentDraft draft,
    List<List<SessionHistoryItem>> sessions,
  ) {
    final stored = open[part];
    final set = draft.changes.containsKey(part)
        ? draft.changes[part]
        : stored?.rest ?? stored?.range;
    if (set != null) return set;
    final recited = sessions.expand((page) => page);
    if (lastRecitation(recited, part.wire) == null) return firstRange;
    final divisions = ref.watch(quranDivisionsProvider).pages.lastOrNull;
    return nextPlace(recited, part.wire, divisions) ?? firstRange;
  }

  String _failureMessage(ProgressFailure failure) => switch (failure) {
        ProgressFailure.network => labels.text(
            'الحفظ يحتاج إلى اتصال. لم يتأكد حفظ الواجب؛ حاول مرة أخرى.',
            'Saving needs a connection. The assignment is not confirmed yet; try again.'),
        ProgressFailure.rateLimited => labels.tooManyRequests,
        _ => labels.text('تعذر حفظ الواجب. حاول مرة أخرى.',
            'Could not save the assignment. Try again.'),
      };
}

/// Saves what was changed in [student]'s assignment.
class AssignmentSaveButton extends ConsumerWidget {
  const AssignmentSaveButton(
      {super.key, required this.student, required this.labels});

  final StudentInCircle student;
  final ProgressLabels labels;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final draft = ref.watch(nextAssignmentProvider(student));
    return FilledButton(
      key: const Key('assignmentSave'),
      onPressed: draft.canSave
          ? ref.read(nextAssignmentProvider(student).notifier).save
          : null,
      child: Text(
          draft.isSending
              ? labels.text('جارٍ الحفظ…', 'Saving…')
              : labels.text('حفظ الواجب', 'Save assignment'),
          textAlign: TextAlign.center),
    );
  }
}

/// One part with its range, what is left of it, and the fields that change it.
class _PartRow extends StatelessWidget {
  const _PartRow({
    required this.part,
    required this.open,
    required this.draft,
    required this.controller,
    required this.labels,
    required this.opening,
  });

  final AssignmentPart part;

  /// What is stored.
  final OpenPart? open;
  final NextAssignmentDraft draft;
  final NextAssignmentController controller;
  final ProgressLabels labels;

  /// Where the picker starts while this part is open, otherwise null.
  final RecitationRange? opening;

  @override
  Widget build(BuildContext context) {
    final isChanged = draft.changes.containsKey(part);
    final range = isChanged ? draft.changes[part] : open?.range;
    final rest = open?.rest;
    final chosen = switch (opening) {
      null => null,
      final opening => draft.openedRange ?? opening,
    };
    final isOpened = chosen != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.end,
              children: [
                AssignmentPartText(
                    part: part,
                    value: range?.text(rtl: labels.rtl),
                    labels: labels),
                if (isChanged && range != null && range == rest)
                  ProgressStatusChip(
                      icon: Icons.check,
                      label: labels.text('الباقي', 'The rest'),
                      isWaiting: true),
              ],
            ),
            Wrap(children: [
              _action(
                key: 'assignmentOpen',
                label: switch ((isOpened, range)) {
                  (true, _) => labels.text('إغلاق', 'Close'),
                  (_, null) => labels.text('اختيار', 'Choose'),
                  _ => labels.text('تغيير', 'Change'),
                },
                onPressed: draft.opened == null || isOpened
                    ? () => controller.toggle(part)
                    : null,
              ),
              if (range != null)
                _action(
                  key: 'assignmentClear',
                  label: labels.text('مسح', 'Clear'),
                  onPressed: () =>
                      controller.clear(part, isStored: open != null),
                ),
            ]),
          ],
        ),
        if (rest != null && !isChanged)
          OutlinedButton(
            key: Key('assignmentRest-${part.name}'),
            // Accepting it would drop the range being chosen for this part.
            onPressed: draft.isSending || isOpened
                ? null
                : () => controller.set(part, rest),
            child: Text(labels.text(
                'اقتراح: الباقي ${rest.text(rtl: true)}، اضغط للقبول',
                'Suggestion: the rest, ${rest.text(rtl: false)}. Tap to accept')),
          ),
        if (chosen != null) ...[
          const SizedBox(height: 8),
          RecitationRangeFields(
            initialRange: chosen,
            onChanged: controller.chooseRange,
            isAssigning: true,
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            key: const Key('assignmentUseRange'),
            onPressed: () => controller.set(part, chosen),
            child: Text(labels.text('اختيار هذا النطاق', 'Use this range')),
          ),
        ],
      ],
    );
  }

  Widget _action({
    required String key,
    required String label,
    required VoidCallback? onPressed,
  }) =>
      TextButton(
        key: Key('$key-${part.name}'),
        style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
        onPressed: draft.isSending ? null : onPressed,
        child: Text(label,
            semanticsLabel: '$label ${labels.assignmentPart(part)}'),
      );
}
