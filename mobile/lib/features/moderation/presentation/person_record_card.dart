import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/moderation/application/report_providers.dart';
import 'package:halaqaty_mobile/features/moderation/domain/moderation_models.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/moderation_labels.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/moderation_widgets.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/reversal_dialog.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';

/// The reported person's warnings and closures, other reports, and circles.
class PersonRecordCard extends StatelessWidget {
  const PersonRecordCard(
      {super.key, required this.report, required this.labels});

  final StaffReport report;
  final ProgressLabels labels;

  @override
  Widget build(BuildContext context) {
    final words = ModerationLabels(labels.rtl);
    return ModerationCard(
      title: labels.text('سجل الشخص', 'This person’s record'),
      children: [
        Text(words.otherReports(report.otherReports)),
        Text(words.ownedCircles(report.ownedCircles)),
        if (report.history.isEmpty)
          Text(labels.text(
              'لا توجد تحذيرات أو إغلاقات.', 'No warnings or closures.')),
        for (final action in report.history) ...[
          const Divider(),
          _HistoryEntry(reportId: report.id, action: action, labels: labels),
        ],
      ],
    );
  }
}

class _HistoryEntry extends ConsumerWidget {
  const _HistoryEntry({
    required this.reportId,
    required this.action,
    required this.labels,
  });

  final String reportId;
  final AccountAction action;
  final ProgressLabels labels;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final words = ModerationLabels(labels.rtl);
    final reverse = switch (action.kind) {
      AccountActionKind.warning =>
        labels.text('سحب التحذير', 'Withdraw warning'),
      AccountActionKind.closure =>
        labels.text('إعادة فتح الحساب', 'Reopen account'),
      // Nobody reverses what this version cannot name.
      AccountActionKind.unknown => null,
    };
    return Column(
      key: Key('action-${action.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        Text(
          '${words.actionKind(action.kind)}: ${words.reason(action.reason)}',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        WrittenText(action.explanation),
        ProgressNote(labels.dateTime(action.createdAt)),
        if (action.isFromThisReport)
          ProgressNote(labels.text(
              'القرار المسجل على هذا البلاغ', 'Decided on this report')),
        ProgressNote(_standing()),
        if (reverse != null && action.counts)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton(
              key: Key('reverse-${action.id}'),
              onPressed: () {
                ref
                    .read(reportDecisionProvider(reportId).notifier)
                    .clearFailure();
                unawaited(showReversalDialog(context,
                    reportId: reportId, action: action));
              },
              child: Text(reverse),
            ),
          ),
      ],
    );
  }

  String _standing() {
    if (action.reversedAt case final reversedAt?) {
      return '${labels.text('أُلغي هذا القرار', 'Reversed')}: '
          '${labels.dateTime(reversedAt)}';
    }
    if (!action.counts) {
      return labels.text('لم يعد محسوبًا', 'No longer counts');
    }
    return switch (action.expiresAt) {
      final expiresAt? => '${labels.text('محسوب حتى', 'Counts until')}: '
          '${labels.dateTime(expiresAt)}',
      null => labels.text('سارٍ الآن', 'In force'),
    };
  }
}
