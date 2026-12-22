import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsService;
import 'package:halaqaty_mobile/features/progress/application/assessment_controller.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_load_controller.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_models.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';

/// Records a teacher's memorization decision: choose, confirm, then see the
/// saved record.
class AssessmentCard extends StatefulWidget {
  const AssessmentCard({
    super.key,
    required this.state,
    required this.isSuggested,
    required this.canAssess,
    required this.controller,
    required this.labels,
  });

  final AssessmentState state;
  final bool isSuggested;

  /// False when the server says so, and after a refusal until it is asked
  /// again.
  final bool canAssess;
  final AssessmentController controller;
  final ProgressLabels labels;

  @override
  State<AssessmentCard> createState() => _AssessmentCardState();
}

class _AssessmentCardState extends State<AssessmentCard> {
  ProgressLabels get _labels => widget.labels;

  @override
  void didUpdateWidget(AssessmentCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state.recorded != null || widget.state.recorded == null) {
      return;
    }
    // A failure needs no announcement here: its message is a live region.
    unawaited(SemanticsService.sendAnnouncement(
      View.of(context),
      _labels.text('تم تسجيل القرار', 'Decision recorded'),
      Directionality.of(context),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return ProgressCard(
      key: const Key('assessmentCard'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Text(_labels.text('تقييم الحفظ', 'Memorization assessment'),
              style: Theme.of(context).textTheme.titleSmall),
          ...switch (widget.state) {
            AssessmentState(:final recorded?) => _recorded(recorded),
            AssessmentState(
              :final outcome?,
              failure: ProgressFailure.unavailable
            ) =>
              _refused(outcome),
            AssessmentState(:final outcome?) => _confirmation(outcome),
            _ => _choices(),
          },
        ],
      ),
    );
  }

  /// Three buttons of equal weight, so none reads as the expected answer.
  List<Widget> _choices() => [
        ProgressNote(widget.isSuggested
            ? _labels.text(
                'اقتراح: اكتملت التغطية ولم يُسجّل قرار بعد آخر تلاوة.',
                'Suggested: coverage is complete and no decision follows the latest recitation.')
            : _labels.text('يمكن التقييم عند أي نسبة تغطية.',
                'You can assess at any coverage.')),
        for (final outcome in [
          AssessmentOutcome.memorized,
          AssessmentOutcome.needsRevision,
          AssessmentOutcome.deferred,
        ])
          OutlinedButton(
            key: Key('assessment-${outcome.name}'),
            onPressed: () => widget.controller.choose(outcome),
            child: Text(outcome == AssessmentOutcome.deferred
                ? _labels.text('تأجيل القرار', 'Defer decision')
                : _labels.outcome(outcome)),
          ),
      ];

  List<Widget> _confirmation(AssessmentOutcome outcome) {
    final AssessmentState(:isSending, :failure) = widget.state;
    return [
      Text('${_labels.text('تأكيد القرار', 'Confirm decision')}: '
          '${_labels.outcome(outcome)}'),
      if (failure case final failure?)
        Semantics(
            liveRegion: true, child: ProgressNote(_failureMessage(failure))),
      FilledButton(
        key: const Key('assessmentConfirm'),
        onPressed: isSending ? null : widget.controller.confirm,
        child: Text(isSending
            ? _labels.text('جارٍ التسجيل…', 'Recording…')
            : _labels.text('تأكيد', 'Confirm')),
      ),
      OutlinedButton(
        key: const Key('assessmentCancel'),
        onPressed: isSending ? null : widget.controller.cancel,
        child: Text(_labels.text('إلغاء', 'Cancel')),
      ),
    ];
  }

  String _failureMessage(ProgressFailure failure) => switch (failure) {
        ProgressFailure.network => _labels.text(
            'التقييم يحتاج إلى اتصال. لم يتأكد تسجيل القرار؛ أكّده مرة أخرى.',
            'Assessment needs a connection. The decision is not confirmed yet; confirm it again.'),
        ProgressFailure.conflict => _labels.text(
            'تغيّرت بيانات هذا القرار. راجع السورة ثم أكّده مرة أخرى.',
            'This decision changed. Review the Surah, then confirm again.'),
        ProgressFailure.rateLimited => _labels.tooManyRequests,
        ProgressFailure.unavailable || ProgressFailure.unknown => _labels.text(
            'تعذر تسجيل القرار. حاول مرة أخرى.',
            'Could not record the decision. Try again.'),
      };

  List<Widget> _refused(AssessmentOutcome outcome) => [
        Semantics(
          liveRegion: true,
          child: Text(widget.canAssess
              ? _labels.text('رُفض هذا القرار، ويمكنك الاختيار مرة أخرى.',
                  'This decision was refused. You can choose again.')
              : _labels.text('لم يعد بإمكانك تسجيل هذا القرار',
                  'You can no longer record this decision')),
        ),
        ProgressNote('${_labels.text('لم يُسجّل', 'Not recorded')}: '
            '${_labels.outcome(outcome)}'),
        if (widget.canAssess)
          OutlinedButton(
            key: const Key('assessmentAgain'),
            onPressed: widget.controller.cancel,
            child: Text(_labels.text('العودة إلى الخيارات', 'Back to choices')),
          ),
      ];

  List<Widget> _recorded(SurahAssessment recorded) => [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Icon(Icons.check,
                size: 20,
                applyTextScaling: true,
                color: Theme.of(context).colorScheme.primary),
            Expanded(
              child: Text(
                  '${_labels.text('تم تسجيل القرار', 'Decision recorded')}: '
                  '${_labels.outcome(recorded.outcome)}'),
            ),
          ],
        ),
        ProgressNote(_labels.facts([
          '${_labels.text('المعلم', 'Teacher')}: '
              '${_labels.person(recorded.teacherName)}',
          _labels.date(recorded.assessedAt, withYear: true),
        ])),
        if (widget.canAssess)
          OutlinedButton(
            key: const Key('assessmentAgain'),
            onPressed: widget.controller.cancel,
            child: Text(_labels.text('تغيير القرار', 'Change decision')),
          ),
      ];
}
