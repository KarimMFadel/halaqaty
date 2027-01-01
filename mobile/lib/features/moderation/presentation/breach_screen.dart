import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/chat/presentation/chat_safety_widgets.dart'
    show CodePointLimitFormatter;
import 'package:halaqaty_mobile/features/moderation/application/report_providers.dart';
import 'package:halaqaty_mobile/features/moderation/domain/moderation_models.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/moderation_labels.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/moderation_widgets.dart';
import 'package:halaqaty_mobile/features/profile/presentation/closure_widgets.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';

/// The reason and explanation of a breach, then a warning or a closure. It
/// opens over the report and returns there once the report is decided.
class BreachScreen extends ConsumerWidget {
  const BreachScreen({super.key, required this.reportId});

  final String reportId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final labels = watchMyProgressLabels(context, ref);
    final words = ModerationLabels(labels.rtl);
    final report = ref.watch(staffReportProvider(reportId)).pages.lastOrNull;
    final form = ref.watch(reportDecisionProvider(reportId));
    final controller = ref.read(reportDecisionProvider(reportId).notifier);
    return ProgressScaffold(
      title: labels.text('تأكيد مخالفة', 'Confirm a breach'),
      subtitle: report == null ? null : words.person(report.reported),
      slivers: [
        if (report != null)
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: moderationSpacing,
              children: [
                _ReasonChoice(
                    form: form, controller: controller, labels: labels),
                _Explanation(
                    form: form, controller: controller, labels: labels),
                if (report.canRemoveMessage)
                  CheckboxListTile(
                    key: const Key('breachRemoveMessage'),
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: form.removesMessage,
                    onChanged: form.isSending
                        ? null
                        : (removes) =>
                            controller.setRemovesMessage(removes ?? false),
                    title: Text(labels.text('حذف الرسالة من المحادثة أيضًا',
                        'Also remove the message from the chat')),
                    subtitle: Text(labels.text(
                        'عند إغلاق الحساب تُحذف الرسائل في كل البلاغات المفتوحة عن هذا الشخص.',
                        'Closing the account removes the messages in all open reports about this person.')),
                  ),
                if (form.isIncomplete)
                  ClosureMessage(
                    key: const Key('breachIncomplete'),
                    text: labels.text(
                        'اختر السبب واكتب شرحًا من $explanationMinLength أحرف على الأقل.',
                        'Choose a reason and write at least $explanationMinLength characters.'),
                  ),
                if (form.failure case final failure?)
                  ClosureMessage(
                    key: const Key('breachFailure'),
                    text: words.failure(failure),
                  ),
                _BreachButtons(report: report, form: form, labels: labels),
              ],
            ),
          ),
      ],
    );
  }
}

class _ReasonChoice extends StatelessWidget {
  const _ReasonChoice(
      {required this.form, required this.controller, required this.labels});

  final ReportDecisionState form;
  final ReportDecisionController controller;
  final ProgressLabels labels;

  @override
  Widget build(BuildContext context) => ModerationCard(
        title: labels.text('سبب المخالفة', 'Reason'),
        children: [
          RadioGroup<ModerationReason>(
            groupValue: form.reason,
            onChanged: (reason) {
              if (reason != null) controller.chooseReason(reason);
            },
            child: Column(
              children: [
                for (final reason in ModerationReason.values
                    .where((reason) => reason != ModerationReason.unknown))
                  // The card is painted above the list's own Material.
                  Material(
                    type: MaterialType.transparency,
                    child: RadioListTile<ModerationReason>(
                      key: Key('breachReason-${reason.name}'),
                      contentPadding: EdgeInsets.zero,
                      enabled: !form.isSending,
                      value: reason,
                      title: Text(ModerationLabels(labels.rtl).reason(reason)),
                      subtitle: reason.isSerious
                          ? Text(labels.text('سبب خطير', 'Serious'))
                          : null,
                    ),
                  ),
              ],
            ),
          ),
        ],
      );
}

class _Explanation extends StatelessWidget {
  const _Explanation(
      {required this.form, required this.controller, required this.labels});

  final ReportDecisionState form;
  final ReportDecisionController controller;
  final ProgressLabels labels;

  @override
  Widget build(BuildContext context) => TextFormField(
        key: const Key('breachExplanation'),
        initialValue: form.explanation,
        enabled: !form.isSending,
        onChanged: controller.writeExplanation,
        inputFormatters: const [CodePointLimitFormatter(explanationMaxLength)],
        minLines: 3,
        maxLines: 6,
        decoration: InputDecoration(
          labelText: labels.text('الشرح', 'Explanation'),
          helperText: labels.text(
              'يقرأ الشخص هذا النص كما هو. لا تذكر فيه من أرسل البلاغ.',
              'The person reads this as you write it. Do not say who reported them.'),
          helperMaxLines: 5,
          counterText:
              '${form.explanation.trim().runes.length}/$explanationMaxLength',
        ),
      );
}

class _BreachButtons extends ConsumerWidget {
  const _BreachButtons(
      {required this.report, required this.form, required this.labels});

  final StaffReport report;
  final ReportDecisionState form;
  final ProgressLabels labels;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canClose = report.canCloseFor(form.reason);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: moderationSpacing,
      children: [
        FilledButton(
          key: const Key('breachWarn'),
          onPressed: form.isSending
              ? null
              : () => _send(context, ref, BreachDecision.warn),
          child: form.isSending
              ? const ClosureProgress()
              : Text(labels.text('إرسال تحذير', 'Send a warning')),
        ),
        OutlinedButton(
          key: const Key('breachClose'),
          style: OutlinedButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error),
          onPressed: form.isSending || !canClose
              ? null
              : () => _confirmClosure(context, ref),
          child: Text(labels.text('إغلاق الحساب', 'Close account')),
        ),
        if (!canClose)
          Text(
            labels.text(
                'يُتاح إغلاق الحساب عند التكرار بعد تحذير سارٍ يسبق ما حدث، أو لسبب خطير.',
                'Closing is available for a repeat after a warning in force from before this happened, or for a serious reason.'),
            key: const Key('breachCloseUnavailable'),
          ),
      ],
    );
  }

  Future<void> _confirmClosure(BuildContext context, WidgetRef ref) async {
    final controller = ref.read(reportDecisionProvider(report.id).notifier);
    if (!controller.validate()) return;
    final words = ModerationLabels(labels.rtl);
    final isConfirmed = await confirmModeration(
      context,
      title: words.closeQuestion(words.person(report.reported)),
      isDestructive: true,
      facts: [
        labels.text(
            'سيُسجَّل خروج هذا الشخص من كل أجهزته، ولن يمكنه الدخول مرة أخرى.',
            'They are signed out on every device and cannot sign in again.'),
        if (report.ownedCircles > 0) words.circlesArchived(report.ownedCircles),
        if (report.canRemoveMessage && form.removesMessage)
          labels.text(
              'تُحذف لدى الجميع الرسائل المبلَّغ عنها في كل البلاغات المفتوحة عن هذا الشخص، ولا تعيدها إعادة فتح الحساب.',
              'The reported messages in all open reports about this person are deleted for everyone, and reopening the account does not bring them back.'),
        labels.text('يمكن إعادة فتح الحساب ما لم تُمحَ بياناته.',
            'The account can be reopened until its data is erased.'),
      ],
      confirmLabel: labels.text('إغلاق الحساب', 'Close account'),
      cancelLabel: words.cancel,
    );
    if (isConfirmed && context.mounted) {
      await _send(context, ref, BreachDecision.close);
    }
  }

  Future<void> _send(
      BuildContext context, WidgetRef ref, BreachDecision decision) async {
    final provider = reportDecisionProvider(report.id);
    final isRecorded =
        await ref.read(provider.notifier).confirmBreach(decision);
    if (!context.mounted) return;
    if (isRecorded) {
      announceSaved(context, ModerationLabels(labels.rtl).decisionRecorded);
    }
    // The report itself shows what changed, and why this was refused.
    final isOutdated = ref.read(provider).failure?.isReportOutdated ?? false;
    if (isRecorded || isOutdated) Navigator.of(context).pop();
  }
}
