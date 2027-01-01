import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/chat/presentation/chat_safety_widgets.dart'
    show CodePointLimitFormatter;
import 'package:halaqaty_mobile/features/moderation/application/report_providers.dart';
import 'package:halaqaty_mobile/features/moderation/domain/moderation_models.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/moderation_labels.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/moderation_widgets.dart';
import 'package:halaqaty_mobile/features/profile/presentation/closure_widgets.dart';

/// Asks for a note, then reverses [action]. A failed attempt keeps the note.
Future<void> showReversalDialog(
  BuildContext context, {
  required String reportId,
  required AccountAction action,
}) =>
    showDialog<void>(
      context: context,
      builder: (_) => _ReversalDialog(reportId: reportId, action: action),
    );

class _ReversalDialog extends ConsumerStatefulWidget {
  const _ReversalDialog({required this.reportId, required this.action});

  final String reportId;
  final AccountAction action;

  @override
  ConsumerState<_ReversalDialog> createState() => _ReversalDialogState();
}

class _ReversalDialogState extends ConsumerState<_ReversalDialog> {
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _reverse() async {
    final provider = reportDecisionProvider(widget.reportId);
    final isReversed =
        await ref.read(provider.notifier).reverse(widget.action.id, _note.text);
    if (!mounted) return;
    if (isReversed) {
      final rtl = Directionality.of(context) == TextDirection.rtl;
      announceSaved(context, ModerationLabels(rtl).decisionReversed);
    }
    // The report behind the dialog explains a refusal that cannot be retried.
    final isOutdated = ref.read(provider).failure?.isReportOutdated ?? false;
    if (isReversed || isOutdated) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final words = ModerationLabels(rtl);
    final state = ref.watch(reportDecisionProvider(widget.reportId));
    final (title, effect, confirm) = _wording(rtl);
    return AlertDialog(
      scrollable: true,
      title: Text(title),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Text(effect),
          if (widget.action.kind == AccountActionKind.closure) ...[
            Text(rtl
                ? 'تعود الحلقات التي ما زال يملكها إلى العمل فقط إذا لم يكن قد طلب حذف حسابه أو أوقفه مؤقتًا.'
                : 'The circles they still own open again only if they had not asked for deletion or paused the account.'),
            Text(rtl
                ? 'إذا طلب الشخص حذف بياناته، فسيبقى موعد المحو كما هو، وعليه أن يستعيد حسابه بنفسه قبل هذا الموعد.'
                : 'If the person asked for deletion, the erasure date stays, and they must restore the account themselves before it.'),
            Text(rtl
                ? 'لا يرسل التطبيق إلى الشخص إشعارًا بإعادة الفتح.'
                : 'The app does not notify the person that the account was reopened.'),
          ],
          TextField(
            key: const Key('reversalNote'),
            controller: _note,
            enabled: !state.isSending,
            inputFormatters: const [
              CodePointLimitFormatter(reversalNoteMaxLength)
            ],
            minLines: 1,
            maxLines: 4,
            decoration: InputDecoration(
              labelText: rtl ? 'سبب التراجع' : 'Why it is reversed',
              helperText: rtl
                  ? '$reversalNoteMinLength أحرف على الأقل'
                  : 'At least $reversalNoteMinLength characters',
              helperMaxLines: 3,
            ),
          ),
          if (state.failure case final failure?)
            ClosureMessage(text: words.failure(failure)),
        ],
      ),
      actions: [
        TextButton(
          onPressed: state.isSending ? null : () => Navigator.pop(context),
          child: Text(words.cancel),
        ),
        ValueListenableBuilder(
          valueListenable: _note,
          builder: (_, note, __) => FilledButton(
            key: const Key('reversalConfirm'),
            onPressed: !state.isSending &&
                    isWithinLength(
                        note.text, reversalNoteMinLength, reversalNoteMaxLength)
                ? _reverse
                : null,
            child: state.isSending ? const ClosureProgress() : Text(confirm),
          ),
        ),
      ],
    );
  }

  /// The question, what reversing does, and the button.
  (String, String, String) _wording(bool rtl) => switch (widget.action.kind) {
        AccountActionKind.closure => rtl
            ? (
                'إعادة فتح الحساب؟',
                'يمكن للشخص الدخول مرة أخرى، وتعود البلاغات الأخرى عنه إلى المراجعة.',
                'إعادة الفتح'
              )
            : (
                'Reopen the account?',
                'The person can sign in again, and the other reports about them are open again for review.',
                'Reopen'
              ),
        // The page offers no reversal of an unknown kind.
        AccountActionKind.warning || AccountActionKind.unknown => rtl
            ? ('سحب التحذير؟', 'لن يُحسب هذا التحذير بعد الآن.', 'سحب')
            : (
                'Withdraw the warning?',
                'This warning no longer counts.',
                'Withdraw'
              ),
      };
}
