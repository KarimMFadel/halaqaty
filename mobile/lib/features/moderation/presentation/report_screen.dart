import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/deleted_user.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/features/moderation/application/moderation_failure.dart';
import 'package:halaqaty_mobile/features/moderation/application/report_providers.dart';
import 'package:halaqaty_mobile/features/moderation/domain/moderation_models.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/breach_screen.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/moderation_labels.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/moderation_widgets.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/person_record_card.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/reported_message_card.dart';
import 'package:halaqaty_mobile/features/profile/presentation/closure_widgets.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';

/// One report with everything app staff need to decide it.
class ReportScreen extends ConsumerWidget {
  const ReportScreen({super.key, required this.reportId});

  final String reportId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final labels = watchMyProgressLabels(context, ref);
    final provider = staffReportProvider(reportId);
    final state = ref.watch(provider);
    final controller = ref.read(provider.notifier);
    final failure =
        ref.watch(reportDecisionProvider(reportId).select((s) => s.failure));
    return RefreshIndicator(
      onRefresh: controller.reload,
      child: ProgressScaffold(
        title: labels.text('مراجعة البلاغ', 'Review report'),
        slivers: [
          ProgressLoadSliver(
            key: ValueKey(provider),
            state: state,
            labels: labels,
            onRetry: controller.load,
            unavailableTitle: labels.text(
                'هذا البلاغ غير متاح', 'This report is not available'),
            builder: (pages) => SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: moderationSpacing,
                children: [
                  if (state.failure != null)
                    ProgressRefreshFailed(
                      message: labels.text('تعذر تحديث البلاغ.',
                          'Could not refresh the report.'),
                      labels: labels,
                      onRetry: controller.reload,
                    ),
                  ..._parts(pages.last, failure, labels),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The failure stands where the person looks: at the buttons while the
  /// report offers any, at the top once they are gone.
  List<Widget> _parts(
      StaffReport report, ModerationFailure? failure, ProgressLabels labels) {
    final message = failure == null
        ? null
        : ClosureMessage(
            key: const Key('reportFailure'),
            text: ModerationLabels(labels.rtl).failure(failure),
          );
    final hasButtons = report.outcome == null || report.canRemoveMessage;
    return [
      if (message != null && !hasButtons) message,
      _ReportFacts(report: report, labels: labels),
      if (report.target == ReportTarget.message || report.message != null)
        ReportedMessageCard(report: report, labels: labels),
      PersonRecordCard(report: report, labels: labels),
      if (hasButtons) ...[
        if (message != null) message,
        _DecisionButtons(report: report, labels: labels),
      ],
    ];
  }
}

/// Who reported whom, and why.
class _ReportFacts extends StatelessWidget {
  const _ReportFacts({required this.report, required this.labels});

  final StaffReport report;
  final ProgressLabels labels;

  @override
  Widget build(BuildContext context) {
    final words = ModerationLabels(labels.rtl);
    return ModerationCard(
      title: words.target(report.target),
      children: [
        if (report.outcome case final outcome?)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: ProgressStatusChip(
              key: const Key('reportOutcome'),
              icon: Icons.task_alt,
              label: words.outcome(outcome),
            ),
          ),
        if (report.reviewedAt case final reviewedAt?)
          ProgressNote('${labels.text('تاريخ المراجعة', 'Reviewed')}: '
              '${labels.dateTime(reviewedAt)}'),
        _Fact(
          name: labels.text('المبلَّغ عنه', 'Reported person'),
          text: words.person(report.reported),
        ),
        _Fact(
          name: labels.text('صاحب البلاغ', 'Reported by'),
          text: switch (report.reporter) {
            final reporter? => words.person(reporter),
            null => deletedUserName(rtl: labels.rtl),
          },
          detail: words.reporterRole(report.reporterRole),
        ),
        _Fact(
          name: labels.text('السبب', 'Reason'),
          text: words.reason(report.reason),
        ),
        if (report.note case final note? when note.isNotEmpty) ...[
          ProgressNote(labels.text('ملاحظة صاحب البلاغ', 'Reporter’s note')),
          WrittenText(note),
        ],
        ProgressNote('${labels.text('تاريخ البلاغ', 'Sent')}: '
            '${labels.dateTime(report.createdAt)}'),
      ],
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.name, required this.text, this.detail});

  final String name;
  final String text;
  final String? detail;

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ProgressNote(name),
            Text(text, style: Theme.of(context).textTheme.titleSmall),
            if (detail case final detail?) ProgressNote(detail),
          ],
        ),
      );
}

class _DecisionButtons extends ConsumerWidget {
  const _DecisionButtons({required this.report, required this.labels});

  final StaffReport report;
  final ProgressLabels labels;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isSending =
        ref.watch(reportDecisionProvider(report.id).select((s) => s.isSending));
    final isOpen = report.outcome == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: moderationSpacing,
      children: [
        if (isOpen && report.canWarn)
          FilledButton(
            key: const Key('reportConfirmBreach'),
            onPressed: isSending ? null : () => _openBreach(context, ref),
            child: Text(
              labels.text('تحذير أو إغلاق الحساب', 'Warn or close account'),
              textAlign: TextAlign.center,
            ),
          )
        else if (isOpen)
          Text(
            labels.text(
                'لا يمكن تحذير هذا الشخص أو إغلاق حسابه، لأنه من مسؤولي التطبيق أو لأن حسابه مغلق بالفعل.',
                'This person cannot be warned or closed, because they are app staff or the account is already closed.'),
            key: const Key('reportCannotWarn'),
          ),
        if (report.canRemoveMessage && (!isOpen || !report.canWarn))
          OutlinedButton(
            key: const Key('reportRemoveMessage'),
            style: OutlinedButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error),
            onPressed: isSending ? null : () => _removeMessage(context, ref),
            child: Text(labels.text('حذف الرسالة', 'Remove the message'),
                textAlign: TextAlign.center),
          ),
        if (isOpen)
          OutlinedButton(
            key: const Key('reportDismiss'),
            onPressed: isSending ? null : () => _dismiss(context, ref),
            child: isSending
                ? const ClosureProgress()
                : Text(labels.text('لا توجد مخالفة', 'No breach'),
                    textAlign: TextAlign.center),
          ),
      ],
    );
  }

  void _openBreach(BuildContext context, WidgetRef ref) {
    ref.read(reportDecisionProvider(report.id).notifier).clearFailure();
    unawaited(Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => BreachScreen(reportId: report.id))));
  }

  Future<void> _removeMessage(BuildContext context, WidgetRef ref) async {
    final controller = ref.read(reportDecisionProvider(report.id).notifier);
    final words = ModerationLabels(labels.rtl);
    final isConfirmed = await confirmModeration(
      context,
      title: labels.text('حذف الرسالة؟', 'Remove the message?'),
      isDestructive: true,
      facts: [
        labels.text('ستُحذف الرسالة لدى الجميع، ولا يمكن استرجاعها.',
            'The message is deleted for everyone and cannot be restored.'),
      ],
      confirmLabel: labels.text('حذف الرسالة', 'Remove the message'),
      cancelLabel: words.cancel,
    );
    if (!isConfirmed || !controller.mounted) return;
    if (await controller.removeMessage() && context.mounted) {
      announceSaved(context, words.decisionRecorded);
    }
  }

  Future<void> _dismiss(BuildContext context, WidgetRef ref) async {
    final controller = ref.read(reportDecisionProvider(report.id).notifier);
    final words = ModerationLabels(labels.rtl);
    final name = isolatedName(words.person(report.reported));
    final isConfirmed = await confirmModeration(
      context,
      title: labels.text(
          'إنهاء البلاغ دون مخالفة؟', 'End the report with no breach?'),
      facts: [
        labels.text('لن يصل إلى $name أي إشعار. لا يمكن تغيير هذا القرار.',
            '$name is not told. This decision cannot be changed.'),
      ],
      confirmLabel: labels.text('إنهاء البلاغ', 'End report'),
      cancelLabel: words.cancel,
    );
    if (!isConfirmed || !controller.mounted) return;
    if (await controller.dismiss() && context.mounted) {
      announceSaved(context, words.decisionRecorded);
    }
  }
}
