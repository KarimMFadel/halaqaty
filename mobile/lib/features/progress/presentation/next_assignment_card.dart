import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/features/progress/application/next_assignment_providers.dart';
import 'package:halaqaty_mobile/features/progress/domain/next_assignment.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';

/// What the signed-in student prepares for next time. It takes no space while
/// nothing is open.
class NextAssignmentCard extends ConsumerWidget {
  const NextAssignmentCard({
    super.key,
    required this.circleId,
    required this.labels,
  });

  /// Shows one circle, or every circle when null.
  final String? circleId;
  final ProgressLabels labels;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(myAssignmentsProvider);
    if (state.pages.isEmpty && state.failure != null) {
      return ProgressRefreshFailed(
        message: labels.text(
            'تعذر تحميل واجبك القادم.', 'Could not load your next assignment.'),
        labels: labels,
        onRetry: ref.read(myAssignmentsProvider.notifier).load,
      );
    }
    final assignments = [
      for (final assignment in state.pages.expand((page) => page))
        if (circleId == null || assignment.circleId == circleId) assignment,
    ];
    if (assignments.isEmpty) return const SizedBox.shrink();
    return ProgressCard(
      key: const Key('nextAssignmentCard'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Text(labels.text('واجبك القادم', 'Your next assignment'),
              style: Theme.of(context).textTheme.titleMedium),
          for (final (index, assignment) in assignments.indexed) ...[
            if (index > 0) const Divider(),
            ProgressNote(labels.name(assignment.circleName)),
            for (final MapEntry(key: part, value: open)
                in assignment.parts.entries)
              AssignmentPartText(
                part: part,
                value: open.range.text(rtl: labels.rtl),
                labels: labels,
              ),
          ],
        ],
      ),
    );
  }
}

/// A part's name above its range.
class AssignmentPartText extends StatelessWidget {
  const AssignmentPartText({
    super.key,
    required this.part,
    required this.value,
    required this.labels,
  });

  final AssignmentPart part;

  /// Null while the part has no range.
  final String? value;
  final ProgressLabels labels;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ProgressNote(labels.assignmentPart(part)),
          switch (value) {
            final value? => Text(value, style: theme.textTheme.titleSmall),
            null => Text(labels.text('لم يُحدد', 'Not set'),
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          },
        ],
      ),
    );
  }
}
