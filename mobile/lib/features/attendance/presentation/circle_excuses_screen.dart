import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/core/deleted_user.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/attendance/application/excuse_providers.dart';
import 'package:halaqaty_mobile/features/attendance/domain/excuse_models.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/excuse_labels.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/excuse_review_screen.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/session_card.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_load_controller.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';

/// A circle's excuse requests by status, for its current teachers and
/// supervisors.
class CircleExcusesScreen extends ConsumerWidget {
  const CircleExcusesScreen({
    super.key,
    required this.circleId,
    required this.circleName,
    this.isArchived = false,
  });

  final String circleId;
  final String circleName;

  /// An archived circle's requests are read-only.
  final bool isArchived;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final labels = watchMyProgressLabels(context, ref);
    final tab = excuseTabProvider(circleId);
    final status = ref.watch(tab);
    final provider =
        circleExcusesProvider((circleId: circleId, status: status));
    final state = ref.watch(provider);
    final controller = ref.read(provider.notifier);
    return ProgressScaffold(
      title: labels.text('أعذار الحلقة', 'Circle excuses'),
      subtitle: circleName,
      tabs: ProgressTabBar<ExcuseStatus>(
        labels: {
          for (final status in ExcuseStatus.values)
            if (status != ExcuseStatus.unknown)
              status: labels.excuseStatus(status),
        },
        selected: status,
        onSelected: (status) => ref.read(tab.notifier).state = status,
      ),
      slivers: [
        if (isArchived)
          SliverPadding(
            padding: const EdgeInsets.only(bottom: 12),
            sliver: SliverToBoxAdapter(
              child: ProgressNote(labels.text(
                  'الحلقة مؤرشفة، فالأعذار للقراءة فقط.',
                  'The circle is archived, so its excuses are read-only.')),
            ),
          ),
        // With more pages left, the list offers Retry at its own end.
        if (state.failure != null && state.pages.isNotEmpty && !state.hasMore)
          SliverToBoxAdapter(
            child: ProgressRefreshFailed(
              message: labels.text(
                  'تعذر تحديث الأعذار.', 'Could not refresh the excuses.'),
              labels: labels,
              onRetry: controller.reload,
            ),
          ),
        ProgressLoadSliver(
          key: ValueKey(provider),
          words: const (ar: 'جارٍ تحميل الأعذار...', en: 'Loading excuses...'),
          state: state,
          labels: labels,
          onRetry: controller.load,
          builder: (pages) => _ExcuseList(
            status: status,
            requests: pages.expand((page) => page),
            state: state,
            onLoadMore: controller.load,
            onReview: (request) => _review(context, request, controller),
            labels: labels,
          ),
        ),
      ],
    );
  }

  Future<void> _review(
    BuildContext context,
    ExcuseRequest request,
    ProgressLoadController<List<ExcuseRequest>> controller,
  ) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) =>
          ExcuseReviewScreen(requestId: request.id, isArchived: isArchived),
    ));
    if (controller.mounted) await controller.reload();
  }
}

class _ExcuseList extends StatelessWidget {
  const _ExcuseList({
    required this.status,
    required this.requests,
    required this.state,
    required this.onLoadMore,
    required this.onReview,
    required this.labels,
  });

  final ExcuseStatus status;
  final Iterable<ExcuseRequest> requests;
  final ProgressLoadState<Object> state;
  final VoidCallback onLoadMore;
  final ValueChanged<ExcuseRequest> onReview;
  final ProgressLabels labels;

  @override
  Widget build(BuildContext context) {
    final open = [...requests.where((request) => request.isApplicable)];
    // Closed requests come last, so they wait until everything is loaded.
    final closed = [
      if (!state.hasMore) ...requests.where((request) => !request.isApplicable),
    ];
    return SliverMainAxisGroup(slivers: [
      if (open.isEmpty && !state.hasMore)
        SliverToBoxAdapter(
          child: ProgressMessage(
            title: status == ExcuseStatus.pending
                ? labels.text(
                    'لا توجد أعذار تنتظر المراجعة', 'No excuses to review')
                : labels.text('لا توجد أعذار هنا', 'No excuses here'),
            hint: labels.text('ستظهر أعذار الطلاب هنا بعد إرسالها.',
                'Students’ excuses appear here once they are sent.'),
          ),
        )
      else
        ProgressPagedList(
          itemCount: open.length,
          itemBuilder: (_, index) => _row(open[index]),
          state: state,
          onLoadMore: onLoadMore,
          labels: labels,
        ),
      if (closed.isNotEmpty) ...[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 8),
            child: Semantics(
              header: true,
              child: Text(labels.text('طلبات مغلقة', 'Closed requests'),
                  style: Theme.of(context).textTheme.titleSmall),
            ),
          ),
        ),
        SliverList.builder(
          itemCount: closed.length,
          itemBuilder: (_, index) => _row(closed[index]),
        ),
      ],
    ]);
  }

  Widget _row(ExcuseRequest request) => _ExcuseRow(
        key: Key('excuse-${request.id}'),
        request: request,
        labels: labels,
        onTap: () => onReview(request),
      );
}

/// One request without its reason, which only the review screen shows.
class _ExcuseRow extends StatelessWidget {
  const _ExcuseRow({
    super.key,
    required this.request,
    required this.labels,
    required this.onTap,
  });

  final ExcuseRequest request;
  final ProgressLabels labels;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: Semantics(
          button: true,
          child: ProgressCard(
            onTap: onTap,
            child: Row(
              children: [
                switch (request.studentName) {
                  final name? => ProgressRowIcon.initial(localizedPersonName(
                      name,
                      rtl: Directionality.of(context) == TextDirection.rtl)),
                  null => const ProgressRowIcon(Icons.person_outline),
                },
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      PersonNameText(request.studentName,
                          style: Theme.of(context).textTheme.titleSmall),
                      ProgressNote(labels.sessionTime(request.startsAt)),
                      ExcuseChip(excuse: request.summary, labels: labels),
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
