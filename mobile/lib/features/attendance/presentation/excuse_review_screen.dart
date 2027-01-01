import 'dart:async';

import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/core/deleted_user.dart';
import 'package:flutter/semantics.dart' show SemanticsService;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/attendance/application/excuse_controllers.dart';
import 'package:halaqaty_mobile/features/attendance/application/excuse_providers.dart';
import 'package:halaqaty_mobile/features/attendance/domain/excuse_models.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/excuse_details.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/excuse_labels.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/session_card.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';

/// One student's request, where a current teacher or supervisor decides.
class ExcuseReviewScreen extends ConsumerWidget {
  const ExcuseReviewScreen({
    super.key,
    required this.requestId,
    this.isArchived = false,
  });

  final String requestId;

  /// Whether the circle is known to be archived. A notification does not say,
  /// and then the server refuses the decision.
  final bool isArchived;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final labels = watchMyProgressLabels(context, ref);
    final ExcuseLookup lookup = (requestId: requestId, occurrence: null);
    final review = excuseReviewProvider(lookup);
    final reviewState = ref.watch(review);
    final viewerId =
        ref.watch(authControllerProvider.select((auth) => auth.user?.id));
    ref.listen(review.select((state) => state.recorded), (_, recorded) {
      if (recorded == null) return;
      unawaited(SemanticsService.sendAnnouncement(
        View.of(context),
        labels.text('تم تسجيل القرار', 'Decision recorded'),
        Directionality.of(context),
      ));
    });
    return ProgressScaffold(
      title: labels.text('مراجعة العذر', 'Review excuse'),
      slivers: [
        ExcuseRequestSliver(
          lookup: lookup,
          labels: labels,
          partsOf: (request) => _parts(request!, viewerId, reviewState,
              ref.watch(review.notifier), labels),
        ),
      ],
    );
  }

  List<Widget> _parts(
          ExcuseRequest request,
          String? viewerId,
          ExcuseReviewState state,
          ExcuseReviewController controller,
          ProgressLabels labels) =>
      [
        _StudentCard(request: request, labels: labels),
        ExcuseReasonCard(
          request: request,
          privacy: labels.text('خاص، ولا يظهر في التقدم ولا في الإشعارات.',
              'Private. It does not appear in progress or notifications.'),
          labels: labels,
        ),
        if (_readOnlyNote(request, viewerId, labels) case final note?)
          Text(note, key: const Key('excuseReadOnly'))
        else
          _Decision(
            request: request,
            state: state,
            controller: controller,
            labels: labels,
          ),
        ExcuseDecisions(decisions: request.decisions, labels: labels),
      ];

  /// Why this reader gets no decision buttons, or null when they do.
  String? _readOnlyNote(
      ExcuseRequest request, String? viewerId, ProgressLabels labels) {
    if (!request.isApplicable) {
      return labels.text('أُلغيت الجلسة أو تغيّر موعدها، فلا حاجة إلى قرار.',
          'The session was cancelled or moved, so no decision is needed.');
    }
    if (request.studentId == viewerId) {
      return labels.text(
          'لا يمكنك مراجعة عذرك.', 'You cannot review your own excuse.');
    }
    return isArchived
        ? labels.text('الحلقة مؤرشفة، فالعذر للقراءة فقط.',
            'The circle is archived, so this excuse is read-only.')
        : null;
  }
}

class _StudentCard extends StatelessWidget {
  const _StudentCard({required this.request, required this.labels});

  final ExcuseRequest request;
  final ProgressLabels labels;

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: ProgressCard(
          margin: EdgeInsets.zero,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              switch (request.studentName) {
                final name? => ProgressRowIcon.initial(localizedPersonName(name,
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
                    ProgressNote(request.circleName),
                    ProgressNote(labels.sessionTime(request.startsAt)),
                    ExcuseChip(excuse: request.summary, labels: labels),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
}

/// The choice, or the decision in effect with a way to change it.
class _Decision extends StatelessWidget {
  const _Decision({
    required this.request,
    required this.state,
    required this.controller,
    required this.labels,
  });

  final ExcuseRequest request;
  final ExcuseReviewState state;
  final ExcuseReviewController controller;
  final ProgressLabels labels;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: excuseSpacing,
        children: [
          if (state.failure case final failure?)
            ExcuseFailureNote(labels.decisionFailure(failure)),
          if (request.status == ExcuseStatus.pending || state.isChanging)
            ..._choices(context)
          else ...[
            Text(labels.staffEffect(request), key: const Key('excuseEffect')),
            if (request.status != ExcuseStatus.unknown)
              OutlinedButton(
                key: const Key('excuseChange'),
                onPressed: controller.change,
                child: Text(labels.text('تغيير القرار', 'Change decision')),
              ),
          ],
        ],
      );

  /// Two buttons of equal weight, so neither reads as the expected answer.
  List<Widget> _choices(BuildContext context) {
    final buttons = [
      _choice(ExcuseStatus.approved, labels.text('قبول العذر', 'Accept')),
      _choice(
          ExcuseStatus.rejected, labels.text('عدم القبول', 'Do not accept')),
    ];
    return [
      ProgressNote(labels.text(
          'سيصل الطالب إشعار بالقرار، ويمكنك تغييره لاحقًا.',
          'The student is notified of the decision. You can change it later.')),
      if (usesLargeText(context))
        ...buttons
      else
        Row(spacing: 12, children: [
          for (final button in buttons) Expanded(child: button),
        ]),
      if (state.isChanging)
        TextButton(
          key: const Key('excuseKeepDecision'),
          onPressed: state.sending == null ? controller.cancel : null,
          child: Text(labels.text('إلغاء', 'Cancel')),
        ),
    ];
  }

  Widget _choice(ExcuseStatus decision, String label) => OutlinedButton(
        key: Key('excuseDecision-${decision.name}'),
        onPressed:
            state.sending == null ? () => controller.decide(decision) : null,
        child: Text(
          state.sending == decision
              ? labels.text('جارٍ التسجيل…', 'Recording…')
              : label,
          textAlign: TextAlign.center,
        ),
      );
}
