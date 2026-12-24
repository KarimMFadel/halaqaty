import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/support_contact.dart';
import 'package:halaqaty_mobile/features/moderation/application/warning_providers.dart';
import 'package:halaqaty_mobile/features/moderation/domain/moderation_models.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/moderation_labels.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/moderation_widgets.dart';
import 'package:halaqaty_mobile/features/profile/presentation/closure_widgets.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';

/// The signed-in person's warnings that still count. Nobody else sees them,
/// except app staff.
class WarningsScreen extends ConsumerWidget {
  const WarningsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final labels = watchMyProgressLabels(context, ref);
    final state = ref.watch(myWarningsProvider);
    final controller = ref.read(myWarningsProvider.notifier);
    return RefreshIndicator(
      onRefresh: controller.reload,
      child: ProgressScaffold(
        title: ModerationLabels(labels.rtl).warning,
        slivers: [
          ProgressLoadSliver(
            key: ValueKey(myWarningsProvider),
            state: state,
            labels: labels,
            onRetry: controller.load,
            builder: (pages) => SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: moderationSpacing,
                children: [
                  if (state.failure != null)
                    ProgressRefreshFailed(
                      message: labels.text(
                          'تعذر تحديث الصفحة.', 'Could not refresh the page.'),
                      labels: labels,
                      onRetry: controller.reload,
                    ),
                  ..._warnings(pages.last, labels),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _warnings(List<AccountWarning> warnings, ProgressLabels labels) {
    if (warnings.isEmpty) {
      return [
        ProgressMessage(
          title: labels.text(
              'لا توجد تحذيرات على حسابك', 'Your account has no warnings'),
          hint: labels.text(
              'لا يلزمك أي إجراء.', 'You do not need to do anything.'),
        ),
      ];
    }
    return [
      for (final warning in warnings)
        _WarningCard(
          key: Key('warning-${warning.id}'),
          warning: warning,
          labels: labels,
        ),
      SelectableText(objectionText(rtl: labels.rtl)),
      ProgressNote(labels.text('لا يرى هذه الصفحة إلا أنت ومسؤولو التطبيق.',
          'Only you and app staff can see this.')),
    ];
  }
}

class _WarningCard extends StatelessWidget {
  const _WarningCard({super.key, required this.warning, required this.labels});

  final AccountWarning warning;
  final ProgressLabels labels;

  @override
  Widget build(BuildContext context) {
    final words = ModerationLabels(labels.rtl);
    final createdAt = labels.date(warning.createdAt, withYear: true);
    final expiresAt = labels.date(warning.expiresAt, withYear: true);
    return ModerationCard(
      title: words.reason(warning.reason),
      children: [
        WrittenText(warning.explanation),
        ProgressNote(
            '${labels.text('تاريخ التحذير', 'Warning date')}: $createdAt'),
        ClosureDateBlock(
            text: labels.text('يتوقف احتساب هذا التحذير في $expiresAt.',
                'This warning stops counting on $expiresAt.')),
        Text(labels.text(
            'إذا ارتكبت أي مخالفة أخرى قبل هذا التاريخ فقد يُغلق حسابك.',
            'If you break the rules again in any way before then, your account may be closed.')),
        if (warning.ownedCircles > 0)
          Text(words.myCirclesWouldBeArchived(warning.ownedCircles)),
        _Acknowledgement(warning: warning, labels: labels),
      ],
    );
  }
}

class _Acknowledgement extends ConsumerWidget {
  const _Acknowledgement({required this.warning, required this.labels});

  final AccountWarning warning;
  final ProgressLabels labels;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (warning.acknowledgedAt case final acknowledgedAt?) {
      return Semantics(
        liveRegion: true,
        child: ProgressNote(
            '${labels.text('أكدت القراءة', 'You confirmed reading this')}: '
            '${labels.dateTime(acknowledgedAt)}'),
      );
    }
    final state = ref.watch(acknowledgementProvider);
    final failure = state.warningId == warning.id ? state.failure : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        if (failure != null)
          ClosureMessage(text: ModerationLabels(labels.rtl).failure(failure)),
        FilledButton(
          key: Key('acknowledge-${warning.id}'),
          onPressed: state.isSending
              ? null
              : () => unawaited(ref
                  .read(acknowledgementProvider.notifier)
                  .acknowledge(warning.id)),
          child: state.isSending && state.warningId == warning.id
              ? const ClosureProgress()
              : Text(labels.text('قرأت التحذير', 'I have read this')),
        ),
      ],
    );
  }
}
