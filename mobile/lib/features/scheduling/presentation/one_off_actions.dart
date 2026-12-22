import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/scheduling/application/calendar_controller.dart';
import 'package:halaqaty_mobile/features/scheduling/data/calendar_api_client.dart';
import 'package:halaqaty_mobile/features/scheduling/presentation/one_off_screen.dart';

/// Edit and cancel for one unstarted one-off session, shown on its calendar
/// card to the circle's teachers and supervisors.
class OneOffActions extends ConsumerWidget {
  const OneOffActions({
    super.key,
    required this.item,
    required this.rtl,
    required this.onChanged,
  });

  final CalendarItem item;
  final bool rtl;

  /// Called after the session was edited or cancelled.
  final VoidCallback onChanged;

  /// Whether [item] is a one-off session the reader may still edit or cancel.
  static bool applies(CalendarItem item) =>
      item.scheduleId == null &&
      item.sessionId != null &&
      item.version != null &&
      item.state == 'scheduled' &&
      (item.viewerRole == 'teacher' || item.viewerRole == 'supervisor');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saving = ref.watch(oneOffControllerProvider(item.circleId)).isSaving;
    return Wrap(
      alignment: WrapAlignment.end,
      children: [
        TextButton.icon(
          key: Key('oneOffEdit-${item.occurrenceKey}'),
          onPressed: saving ? null : () => _edit(context, ref),
          icon: const Icon(Icons.edit_outlined),
          label: Text(rtl ? 'تعديل' : 'Edit'),
        ),
        TextButton.icon(
          key: Key('oneOffCancel-${item.occurrenceKey}'),
          onPressed: saving ? null : () => _cancel(context, ref),
          icon: const Icon(Icons.event_busy_outlined),
          label: Text(rtl ? 'إلغاء الجلسة' : 'Cancel session'),
        ),
      ],
    );
  }

  Future<void> _edit(BuildContext context, WidgetRef ref) async {
    final now = ref.read(calendarControllerProvider.notifier).now;
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => OneOffScreen.edit(editing: item, now: now),
    ));
    if (saved == true) onChanged();
  }

  Future<void> _cancel(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(rtl ? 'إلغاء هذه الجلسة؟' : 'Cancel this session?'),
        content: Text(rtl
            ? 'ستظهر الجلسة ملغاة لكل أعضاء الحلقة.'
            : 'Every member of the circle will see it as cancelled.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(rtl ? 'إبقاء الجلسة' : 'Keep session'),
          ),
          FilledButton(
            key: const Key('oneOffCancelConfirm'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(rtl ? 'إلغاء الجلسة' : 'Cancel session'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final controller =
        ref.read(oneOffControllerProvider(item.circleId).notifier);
    if (await controller.cancel(item)) {
      onChanged();
      return;
    }
    if (!context.mounted) return;
    final state = ref.read(oneOffControllerProvider(item.circleId));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        key: const Key('oneOffChangeFailed'),
        content: Text(oneOffChangeFailureCopy(
            state.failure ?? CalendarFailure.unknown,
            state.overlapWarnings,
            rtl)),
      ));
  }
}
