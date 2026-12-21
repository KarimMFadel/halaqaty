import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room_dialog.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

/// The room's header while the person is inside: the circle, whether it is
/// live, how many are present, the lock, and Leave (F-020 FR-005).
class RoomHeader extends StatelessWidget implements PreferredSizeWidget {
  const RoomHeader({
    super.key,
    required this.circleName,
    required this.state,
    required this.onLeave,
  });

  final String? circleName;
  final SessionRoomState state;
  final VoidCallback onLeave;

  /// Room for two lines of title, which grow with large text in [build].
  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight + 12);

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final theme = Theme.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    final present = state.participants.where((p) => p.isCurrentlyPresent);
    final live = state.status == SessionRoomStatus.connected;
    final status = switch (state.status) {
      SessionRoomStatus.connected =>
        SessionUiLabels.livePresent(present.length, rtl),
      // The body says what happened to the connection.
      _ => SessionUiLabels.presentCount(present.length, rtl),
    };
    return AppBar(
      key: const Key('sessionRoomHeader'),
      automaticallyImplyLeading: false,
      toolbarHeight: (kToolbarHeight + 12) * scale,
      titleSpacing: 16,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            circleName ?? (rtl ? SessionUiLabels.title : 'Live session'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          Row(
            children: [
              if (live)
                Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsetsDirectional.only(end: 6),
                  decoration: BoxDecoration(
                      color: theme.colorScheme.error, shape: BoxShape.circle),
                ),
              Flexible(
                child: Text(
                  status,
                  key: const Key('sessionRoomHeaderStatus'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ),
              if (state.isLocked)
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 6),
                  child: Icon(Icons.lock_outline,
                      size: 16,
                      semanticLabel: SessionUiLabels.locked(rtl),
                      key: const Key('sessionRoomHeaderLocked')),
                ),
            ],
          ),
        ],
      ),
      actions: [
        Padding(
          padding: const EdgeInsetsDirectional.only(end: 8),
          child: TextButton(
            key: const Key('sessionRoomLeave'),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: state.isDeparting ? null : onLeave,
            child: Text(SessionUiLabels.leaveAction(rtl)),
          ),
        ),
      ],
      bottom: state.isDeparting
          ? PreferredSize(
              preferredSize: const Size.fromHeight(4),
              child: Semantics(
                liveRegion: true,
                label: SessionUiLabels.waitingForServer(rtl),
                child: const LinearProgressIndicator(
                    key: Key('sessionRoomDeparting')),
              ),
            )
          : null,
    );
  }
}

/// The fixed controls at the bottom of the room. It sits in the Scaffold's
/// bottom slot, so floating messages appear above it and never cover the
/// microphone, and it rises with the keyboard (F-020 FR-015, FR-016).
class RoomBar extends StatelessWidget {
  const RoomBar({super.key, required this.sessionId, required this.onChat});

  final String sessionId;

  /// Null while the chat cannot open.
  final VoidCallback? onChat;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final media = MediaQuery.of(context);
    return Material(
      key: const Key('sessionRoomBar'),
      elevation: 3,
      child: Padding(
        padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  flex: 3,
                  child: SessionRoomMicrophone(
                    sessionId: sessionId,
                    maxNoticeHeight: media.size.height * 0.2,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: OutlinedButton.icon(
                    key: const Key('sessionRoomChat'),
                    style: OutlinedButton.styleFrom(
                        minimumSize: const Size(48, 48)),
                    onPressed: onChat,
                    icon: const Icon(Icons.chat_bubble_outline),
                    label: Text(SessionUiLabels.chat(rtl),
                        textAlign: TextAlign.center),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// What the person sees outside the room: before entering, while entering,
/// after a failed entry, after removal, and after the session ended. Back
/// returns without a question (F-020 story 1, scenarios 5 to 7).
class RoomStatePage extends StatelessWidget {
  const RoomStatePage({
    super.key,
    required this.circleName,
    required this.state,
    required this.canStart,
    required this.onEnter,
    required this.onRetry,
    required this.onLeave,
    required this.onReviewAttendance,
  });

  final String? circleName;
  final SessionRoomState state;
  final bool canStart;
  final VoidCallback onEnter;
  final VoidCallback onRetry;
  final VoidCallback onLeave;
  final VoidCallback onReviewAttendance;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final terminal = state.recovery == SessionRoomRecovery.terminal;
    final (icon, heading, detail, actions) = switch (state.status) {
      SessionRoomStatus.idle => (
          Icons.groups_outlined,
          canStart
              ? SessionUiLabels.notStarted(rtl)
              : SessionUiLabels.sessionLive(rtl),
          SessionUiLabels.enterMicrophoneOff(rtl),
          <Widget>[
            FilledButton(
              key: const Key('sessionRoomPrimaryAction'),
              onPressed: onEnter,
              child: Text(canStart
                  ? (rtl ? SessionUiLabels.start : 'Start session')
                  : (rtl ? SessionUiLabels.join : 'Join')),
            ),
          ],
        ),
      SessionRoomStatus.loading || SessionRoomStatus.connected => (
          null,
          SessionUiLabels.entering(rtl),
          SessionUiLabels.microphoneIsOff(rtl),
          <Widget>[],
        ),
      SessionRoomStatus.error when state.isRemoved => (
          Icons.person_off_outlined,
          SessionUiLabels.removedTitle(rtl),
          SessionUiLabels.removedDetail(rtl),
          <Widget>[_leaveButton(rtl)],
        ),
      SessionRoomStatus.error => (
          Icons.wifi_off,
          terminal
              ? (rtl
                  ? SessionUiLabels.terminalConnectionError
                  : 'Session access has ended')
              : (rtl
                  ? SessionUiLabels.unableToConnect
                  : 'Connection was interrupted'),
          terminal
              ? (rtl
                  ? SessionUiLabels.retryUnavailable
                  : 'Retry is unavailable. Leave the session.')
              : SessionUiLabels.checkInternet(rtl),
          <Widget>[
            if (!terminal)
              FilledButton(
                key: const Key('sessionRoomRetry'),
                onPressed: onRetry,
                child: Text(rtl ? SessionUiLabels.retry : 'Retry'),
              ),
            _leaveButton(rtl),
          ],
        ),
      SessionRoomStatus.ended => (
          Icons.check_circle_outline,
          rtl ? SessionUiLabels.sessionEnded : 'Session ended',
          state.isModerator ? SessionUiLabels.endedForManager(rtl) : '',
          <Widget>[
            OutlinedButton(
              key: const Key('sessionReviewAttendance'),
              onPressed: onReviewAttendance,
              child: Text(rtl ? 'مراجعة الحضور' : 'Review attendance'),
            ),
          ],
        ),
    };
    return Scaffold(
      // Fixed at the bottom, so large text never pushes them out of reach.
      bottomNavigationBar: actions.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (index, action) in actions.indexed) ...[
                      if (index > 0) const SizedBox(height: 8),
                      action,
                    ],
                  ],
                ),
              ),
            ),
      appBar: AppBar(
        title:
            Text(circleName ?? (rtl ? SessionUiLabels.title : 'Live session')),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                key: Key('sessionRoomState-${state.status.name}'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (icon == null)
                    const HalaqatyLoading()
                  else
                    ExcludeSemantics(
                      child: Icon(icon, size: 48, color: scheme.primary),
                    ),
                  const SizedBox(height: 16),
                  Semantics(
                    container: true,
                    liveRegion: true,
                    label: heading,
                    child: ExcludeSemantics(
                      child: Text(heading,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleLarge?.copyWith(
                              color: state.status == SessionRoomStatus.error
                                  ? scheme.error
                                  : null)),
                    ),
                  ),
                  if (detail.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(detail,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(color: scheme.onSurfaceVariant)),
                  ],
                  if (state.status == SessionRoomStatus.idle) ...[
                    const SizedBox(height: 4),
                    Text(rtl ? SessionUiLabels.audioOnly : 'Audio-only session',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(color: scheme.onSurfaceVariant)),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _leaveButton(bool rtl) => OutlinedButton(
        key: const Key('sessionRoomLeave'),
        style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
        onPressed: onLeave,
        child: Text(SessionUiLabels.leaveAction(rtl)),
      );
}
