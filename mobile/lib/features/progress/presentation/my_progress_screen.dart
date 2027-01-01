import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';
import 'package:halaqaty_mobile/features/progress/presentation/circle_filter.dart';
import 'package:halaqaty_mobile/features/progress/presentation/next_assignment_card.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_tabs_screen.dart';

/// The signed-in student's progress, with one circle filter over every tab.
class MyProgressScreen extends ConsumerStatefulWidget {
  const MyProgressScreen({
    super.key,
    required this.onOpenSurah,
    required this.onOpenRecitation,
    this.initialTab,
  });

  /// The tab to open at first, or null for the usual one.
  final ProgressTab? initialTab;
  final void Function(int surahId, String? circleId) onOpenSurah;
  final void Function(String recitationId, String? circleId) onOpenRecitation;

  @override
  ConsumerState<MyProgressScreen> createState() => _MyProgressScreenState();
}

class _MyProgressScreenState extends ConsumerState<MyProgressScreen> {
  @override
  void initState() {
    super.initState();
    final tab = widget.initialTab;
    if (tab == null) return;
    // Providers cannot change while this is being built.
    scheduleMicrotask(() {
      if (mounted) ref.read(progressViewProvider(null).notifier).openTab(tab);
    });
  }

  @override
  Widget build(BuildContext context) {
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
      onOpenSurah: (surahId) => widget.onOpenSurah(surahId, circleId),
      onOpenRecitation: (recitation) =>
          widget.onOpenRecitation(recitation.id, circleId),
    );
  }
}
