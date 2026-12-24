import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/application/student_turn.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/microphone_control.dart';

/// This person's microphone button in one session, while its audio is live.
class SessionRoomMicrophone extends ConsumerWidget {
  const SessionRoomMicrophone({
    super.key,
    required this.sessionId,
    this.maxNoticeHeight = 0,
    this.iconOnly = false,
    this.stacked = false,
    this.showsNotice = true,
  });

  final String sessionId;

  /// See [MicrophoneControl.stacked].
  final bool stacked;

  /// See [MicrophoneControl.showsNotice].
  final bool showsNotice;
  final double maxNoticeHeight;

  /// See [MicrophoneControl.iconOnly].
  final bool iconOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(sessionRoomControllerProvider(sessionId));
    final controller =
        ref.watch(sessionRoomControllerProvider(sessionId).notifier);
    // Follows live audio, not the connection status: audio can outlive the
    // realtime socket.
    if (!state.isAudioLive) return const SizedBox.shrink();
    return MicrophoneControl(
      state: state,
      rtl: Directionality.of(context) == TextDirection.rtl,
      maxNoticeHeight: maxNoticeHeight,
      onOpen: controller.openMicrophone,
      onClose: controller.closeMicrophone,
      onOpenSettings: controller.openMicrophoneSettings,
      iconOnly: iconOnly,
      stacked: stacked,
      showsNotice: showsNotice,
      highlighted: state.status == SessionRoomStatus.connected &&
          highlightMicrophone(state.queueState?.queue, state.currentUserId,
              isModerator: state.isModerator),
    );
  }
}

/// A dialog over the live room. It covers the room's microphone button, so it
/// keeps the same button above its own content (XF-005).
class RoomDialog extends StatelessWidget {
  const RoomDialog({
    super.key,
    required this.sessionId,
    required this.title,
    required this.slivers,
    required this.actions,
  });

  /// The name its route is shown with, so that the room knows that the
  /// microphone button is still on screen.
  static const routeName = 'roomDialog';
  static const routeSettings = RouteSettings(name: routeName);

  final String sessionId;
  final String title;

  /// Scrolls under the microphone button, after the title.
  final List<Widget> slivers;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    // Over the keyboard, or on its side, a phone has no room for fixed actions
    // beside the fixed microphone button, so they scroll with the content.
    final isShort = MediaQuery.sizeOf(context).height -
            MediaQuery.viewInsetsOf(context).bottom <
        360;
    return AlertDialog(
      semanticLabel: title,
      insetPadding:
          EdgeInsets.symmetric(horizontal: 16, vertical: isShort ? 8 : 24),
      contentPadding: EdgeInsets.fromLTRB(16, 16, 16, isShort ? 16 : 0),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SessionRoomMicrophone(
              sessionId: sessionId,
              maxNoticeHeight: MediaQuery.sizeOf(context).height * 0.15,
            ),
            Flexible(
              child: CustomScrollView(
                shrinkWrap: true,
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(title,
                          style: Theme.of(context).dialogTheme.titleTextStyle),
                    ),
                  ),
                  ...slivers,
                  if (isShort)
                    SliverToBoxAdapter(
                      child: OverflowBar(
                        alignment: MainAxisAlignment.end,
                        overflowAlignment: OverflowBarAlignment.end,
                        spacing: 8,
                        children: actions,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: isShort ? null : actions,
    );
  }
}
