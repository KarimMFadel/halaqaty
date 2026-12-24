import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';
import 'package:halaqaty_mobile/features/progress/domain/circle_progress.dart';
import 'package:halaqaty_mobile/features/progress/presentation/circle_progress_screen.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';

/// Circles the signed-in user taught or supervised, open for reading up to the
/// day they left.
class FormerCirclesScreen extends ConsumerWidget {
  const FormerCirclesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final labels = watchMyProgressLabels(context, ref);
    return ProgressScaffold(
      title: labels.text('الحلقات السابقة', 'Former circles'),
      slivers: [
        ProgressLoadSliver(
          key: ValueKey(formerCirclesProvider),
          words: const (
            ar: 'جارٍ تحميل الحلقات السابقة...',
            en: 'Loading former circles...'
          ),
          state: ref.watch(formerCirclesProvider),
          labels: labels,
          onRetry: ref.read(formerCirclesProvider.notifier).load,
          builder: (pages) => _circles(context, pages.single, labels),
        ),
      ],
    );
  }

  Widget _circles(
    BuildContext context,
    List<FormerCircle> circles,
    ProgressLabels labels,
  ) {
    if (circles.isEmpty) {
      return SliverToBoxAdapter(
        child: ProgressMessage(
          title: labels.text('لا توجد حلقات سابقة', 'No former circles'),
          hint: labels.text(
              'تظهر هنا الحلقات التي انتهى وصولك إليها كمعلم أو مشرف.',
              'Circles where your staff access has ended appear here.'),
          action: const ProgressBackButton(),
        ),
      );
    }
    return SliverMainAxisGroup(slivers: [
      SliverPadding(
        padding: const EdgeInsets.only(bottom: 12),
        sliver: SliverToBoxAdapter(
          child: Text(
            labels.text('حلقات انتهى وصولك إليها كمعلم أو مشرف',
                'Circles where your teacher or supervisor access has ended'),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
      ),
      SliverList.builder(
        itemCount: circles.length,
        itemBuilder: (_, index) => _FormerCircleRow(
          key: Key('formerCircle-${circles[index].circleId}'),
          circle: circles[index],
          labels: labels,
        ),
      ),
    ]);
  }
}

class _FormerCircleRow extends StatelessWidget {
  const _FormerCircleRow({
    super.key,
    required this.circle,
    required this.labels,
  });

  final FormerCircle circle;
  final ProgressLabels labels;

  @override
  Widget build(BuildContext context) {
    final lastDay = labels.date(circle.accessUntil, withYear: true);
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: ProgressCard(
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => CircleProgressScreen(
              circleId: circle.circleId,
              circleName: circle.circleName,
            ),
          )),
          child: Row(
            children: [
              const ProgressRowIcon(Icons.groups_outlined),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Text(circle.circleName,
                        style: Theme.of(context).textTheme.titleSmall),
                    ProgressNote(labels.text(
                        'انتهى الوصول في $lastDay', 'Access ended $lastDay')),
                    ProgressStatusChip(
                      icon: Icons.visibility_outlined,
                      label: labels.text('للقراءة فقط', 'Read only'),
                    ),
                  ],
                ),
              ),
              // Material mirrors this direction-aware icon once for RTL.
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}
