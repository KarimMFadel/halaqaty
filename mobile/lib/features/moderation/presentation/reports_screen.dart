import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/features/moderation/application/report_providers.dart';
import 'package:halaqaty_mobile/features/moderation/domain/moderation_models.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/moderation_labels.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/moderation_routes.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';

/// The reports waiting for app staff, and the ones already reviewed.
class ReportsScreen extends ConsumerWidget {
  const ReportsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final labels = watchMyProgressLabels(context, ref);
    final status = ref.watch(reportTabProvider);
    final provider = staffReportsProvider(status);
    final state = ref.watch(provider);
    final controller = ref.read(provider.notifier);

    Future<void> open(ReportSummary report) async {
      await context.push(staffReportPath(report.id));
      // The decision may have moved the report to the other tab.
      if (controller.mounted) await controller.reload();
    }

    return RefreshIndicator(
      onRefresh: controller.reload,
      child: ProgressScaffold(
        title: ModerationLabels(labels.rtl).reports,
        tabs: ProgressTabBar<ReportListStatus>(
          labels: {
            ReportListStatus.open: labels.text('للمراجعة', 'Open'),
            ReportListStatus.reviewed: labels.text('تمت مراجعتها', 'Reviewed'),
          },
          selected: status,
          onSelected: (status) =>
              ref.read(reportTabProvider.notifier).state = status,
        ),
        slivers: [
          // With more pages left, the list offers Retry at its own end.
          if (state.failure != null && state.pages.isNotEmpty && !state.hasMore)
            SliverToBoxAdapter(
              child: ProgressRefreshFailed(
                message: labels.text(
                    'تعذر تحديث البلاغات.', 'Could not refresh the reports.'),
                labels: labels,
                onRetry: controller.reload,
              ),
            ),
          ProgressLoadSliver(
            key: ValueKey(provider),
            state: state,
            labels: labels,
            onRetry: controller.load,
            builder: (pages) {
              final reports = [...pages.expand((page) => page)];
              if (reports.isEmpty && !state.hasMore) {
                return SliverToBoxAdapter(child: _empty(status, labels));
              }
              return ProgressPagedList(
                itemCount: reports.length,
                itemBuilder: (_, index) => _ReportRow(
                  key: Key('report-${reports[index].id}'),
                  report: reports[index],
                  labels: labels,
                  onTap: () => open(reports[index]),
                ),
                state: state,
                onLoadMore: controller.load,
                labels: labels,
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _empty(ReportListStatus status, ProgressLabels labels) =>
      switch (status) {
        ReportListStatus.open => ProgressMessage(
            title: labels.text(
                'لا توجد بلاغات تنتظر المراجعة', 'No reports to review'),
            hint: labels.text('يصلك إشعار عند وصول بلاغ جديد.',
                'You get a notification when a report arrives.'),
          ),
        ReportListStatus.reviewed => ProgressMessage(
            title: labels.text(
                'لا توجد بلاغات مُراجَعة بعد', 'No reviewed reports yet'),
            hint: labels.text('تظهر البلاغات هنا بعد تسجيل القرار.',
                'Reports appear here once a decision is recorded.'),
          ),
      };
}

class _ReportRow extends StatelessWidget {
  const _ReportRow({
    super.key,
    required this.report,
    required this.labels,
    required this.onTap,
  });

  final ReportSummary report;
  final ProgressLabels labels;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final words = ModerationLabels(labels.rtl);
    final name = words.person(report.reported);
    final role = report.reporterRole;
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: ProgressCard(
          onTap: onTap,
          child: Row(
            children: [
              ProgressRowIcon.initial(name),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Text(name, style: Theme.of(context).textTheme.titleSmall),
                    Text(words.reason(report.reason)),
                    ProgressNote(words.target(report.target)),
                    ProgressNote(labels.dateTime(report.createdAt)),
                    if (role != null && role.isStaffOfCircle)
                      ProgressStatusChip(
                        icon: Icons.school_outlined,
                        label: words.sentBy(role),
                        isWaiting: report.outcome == null,
                      ),
                    if (report.outcome case final outcome?)
                      ProgressStatusChip(
                        icon: Icons.task_alt,
                        label: words.outcome(outcome),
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
