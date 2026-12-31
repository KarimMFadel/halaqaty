import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/microphone_control.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room/next_step.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room/room_stage.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room/room_views.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

/// What the person needs to know now, under the header in every view of the
/// room: a lost connection, a failed action, why their microphone is off, and
/// the skip requests a teacher has to answer. Each clears by itself.
class RoomNotices extends ConsumerWidget {
  /// The notices of [sessionId]'s room.
  const RoomNotices({super.key, required this.sessionId});

  final String sessionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final state = ref.watch(sessionRoomControllerProvider(sessionId));
    final controller =
        ref.read(sessionRoomControllerProvider(sessionId).notifier);
    final view = ref.watch(roomViewProvider(sessionId)).view;
    final scheme = Theme.of(context).colorScheme;
    final queueState = state.queueState;
    final queue = queueState?.queue;
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    final skipRequests = !state.isModerator || typing || queue == null
        ? 0
        : queue.entries
            .where((entry) => entry.optOutRequest?.status == 'pending')
            .length;
    final grading = teacherNextStep(queue,
                currentUserId: state.currentUserId,
                gradingEntryId: queueState?.gradingEntryId)
            .main ==
        NextStepAction.saveGrade;
    // A press refused for lack of a connection says so while there is none.
    final microphone = state.isAudioLive ||
            state.microphoneNotice == MicrophoneNotice.refusedOffline
        ? state.microphoneNotice
        : null;
    final offersRetry = state.recovery == SessionRoomRecovery.retryable;
    // Beside "Reconnecting" it tries at once; the room also goes on by itself.
    final retry = OutlinedButton(
      key: const Key('sessionRoomRetry'),
      style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
      onPressed: controller.retry,
      child: Text(rtl ? SessionUiLabels.retry : 'Retry'),
    );
    final notices = [
      if (state.status == SessionRoomStatus.loading)
        _Notice(
          // This can last for minutes, so nothing keeps moving meanwhile.
          leading: offersRetry
              ? const Icon(Icons.wifi_off)
              : SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(
                      strokeWidth: 2.5, color: scheme.primary),
                ),
          text: rtl ? SessionUiLabels.reconnecting : 'Reconnecting...',
          action: offersRetry ? retry : null,
        )
      else if (state.status != SessionRoomStatus.connected)
        _Notice(
          leading: const Icon(Icons.wifi_off),
          text: rtl
              ? SessionUiLabels.unableToConnect
              : 'Connection was interrupted',
          action: retry,
        ),
      // Action failures never render raw errors; the room stays connected.
      if (state.actionErrorMessage != null)
        _Notice(
          leading: Icon(Icons.error_outline, color: scheme.error),
          text: rtl ? SessionUiLabels.actionFailed : 'Action failed',
        ),
      if (queueState?.actionErrorMessage != null)
        _Notice(
          leading: Icon(Icons.error_outline, color: scheme.error),
          text: state.isModerator
              ? (rtl
                  ? SessionUiLabels.queueUpdateFailed
                  : 'Unable to update queue')
              : (rtl
                  ? 'تعذر تأكيد تحديث قائمة التلاوة'
                  : 'Could not confirm the queue update'),
        ),
      if (queueState?.isAssignmentSaved ?? false)
        _Notice(
          leading: Icon(Icons.check, color: scheme.primary),
          text: rtl ? 'حُفظ الواجب' : 'Assignment saved',
        ),
      if (microphone != null)
        _Notice(
          leading: const Icon(Icons.mic_off),
          text: SessionUiLabels.microphoneNotice(microphone, rtl),
          action: microphone == MicrophoneNotice.permissionPermanentlyDenied
              ? MicrophoneSettingsButton(
                  onPressed: controller.openMicrophoneSettings)
              : null,
        ),
      if (skipRequests > 0)
        _Notice(
          key: const Key('queuePendingRequests'),
          text: SessionUiLabels.skipRequests(skipRequests, rtl,
              grading: grading && queue!.gradingRequired,
              // The next assignment and a range to confirm cover the order.
              inOrder: view == RoomView.turn &&
                  !grading &&
                  queueState?.completedTurn == null),
          // Not announced again because the person changed the view.
          spoken: SessionUiLabels.skipRequests(skipRequests, rtl,
              grading: grading && queue!.gradingRequired, inOrder: false),
        ),
    ];
    if (notices.isEmpty) return const SizedBox.shrink();
    return ColoredBox(
      color: scheme.stage,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: notices,
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice(
      {super.key, this.leading, required this.text, this.spoken, this.action});

  final Widget? leading;
  final String text;

  /// What the screen reader hears, when not [text].
  final String? spoken;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final large = roomUsesLargeText(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (leading case final leading?) ...[
                ExcludeSemantics(child: leading),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Semantics(
                    container: true,
                    liveRegion: true,
                    label: spoken ?? text,
                    child: ExcludeSemantics(
                        child: Text(text, style: theme.textTheme.bodyMedium)),
                  ),
                ),
              ),
              if (!large)
                if (action case final action?) ...[
                  const SizedBox(width: 8),
                  action,
                ],
            ],
          ),
          if (large)
            if (action case final action?) action,
        ],
      ),
    );
  }
}
