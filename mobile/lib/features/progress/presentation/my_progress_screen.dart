import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';
import 'package:halaqaty_mobile/features/progress/presentation/circle_filter.dart';
import 'package:halaqaty_mobile/features/progress/presentation/next_assignment_card.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_tabs_screen.dart';

/// The signed-in student's progress, with one circle filter over every tab.
class MyProgressScreen extends ConsumerWidget {
  const MyProgressScreen({
    super.key,
    required this.onOpenSurah,
    required this.onOpenRecitation,
  });

  final void Function(int surahId, String? circleId) onOpenSurah;
  final void Function(String recitationId, String? circleId) onOpenRecitation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final labels = watchMyProgressLabels(context, ref);
    final view = progressViewProvider(null);
    final circleId = ref.watch(view.select((view) => view.circleId));
    return ProgressTabsScreen(
      title: labels.text('تقدمي', 'My progress'),
      filter: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CircleFilter(
            circles: ref.watch(myCirclesProvider),
            selectedId: circleId,
            labels: labels,
            onChanged: ref.read(view.notifier).chooseCircle,
            onRetry: ref.read(myCirclesProvider.notifier).load,
          ),
          NextAssignmentCard(circleId: circleId, labels: labels),
        ],
      ),
      onOpenSurah: (surahId) => onOpenSurah(surahId, circleId),
      onOpenRecitation: (recitation) =>
          onOpenRecitation(recitation.id, circleId),
    );
  }
}
