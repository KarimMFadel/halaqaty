import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/chat/presentation/chat_safety_widgets.dart'
    show CodePointLimitFormatter;
import 'package:halaqaty_mobile/features/moderation/application/report_providers.dart';
import 'package:halaqaty_mobile/features/moderation/domain/moderation_models.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/moderation_labels.dart';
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
                'يمكن للشخص الدخول مرة أخرى، وتعود الحلقات التي أرشفها الإغلاق وما زال يملكها.',
                'إعادة الفتح'
              )
            : (
                'Reopen the account?',
                'The person can sign in again. Circles that the closure archived and that they still own are open again.',
                'Reopen'
              ),
        AccountActionKind.warning => rtl
            ? ('سحب التحذير؟', 'لن يُحسب هذا التحذير بعد الآن.', 'سحب')
            : (
                'Withdraw the warning?',
                'This warning no longer counts.',
                'Withdraw'
              ),
      };
}
