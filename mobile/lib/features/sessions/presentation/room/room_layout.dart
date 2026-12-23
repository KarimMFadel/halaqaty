import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

/// The room's header while the person is inside: the circle, whether it is
/// live, how many are present, the lock, and Leave (F-020 FR-005).
///
/// It grows with its text instead of a fixed toolbar height, so a long title
/// wraps to a second line at large text sizes rather than being cut.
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

  /// The most the header may take; the [Scaffold] places the body under the
  /// height it actually takes, which [build] sizes to its text.
  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight * 5);

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final theme = Theme.of(context);
    final appBarTheme = theme.appBarTheme;
    final present = state.participants.where((p) => p.isCurrentlyPresent);
    final live = state.status == SessionRoomStatus.connected;
    final status = switch (state.status) {
      SessionRoomStatus.connected =>
        SessionUiLabels.livePresent(present.length, rtl),
      // The body says what happened to the connection.
      _ => SessionUiLabels.presentCount(present.length, rtl),
    };
    final background = appBarTheme.backgroundColor ?? theme.colorScheme.surface;
    // As an app bar does: status bar icons that read on this background.
    final overlay = appBarTheme.systemOverlayStyle ??
        (ThemeData.estimateBrightnessForColor(background) == Brightness.dark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlay,
      child: Material(
        key: const Key('sessionRoomHeader'),
        color: background,
        child: SafeArea(
          bottom: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConstrainedBox(
                constraints:
                    const BoxConstraints(minHeight: kToolbarHeight + 12),
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(
                      start: 16, end: 8, top: 6, bottom: 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Semantics(
                              header: true,
                              namesRoute: true,
                              child: Text(
                                circleName ??
                                    (rtl
                                        ? SessionUiLabels.title
                                        : 'Live session'),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: appBarTheme.titleTextStyle ??
                                    theme.textTheme.titleLarge,
                              ),
                            ),
                            Row(
                              children: [
                                if (live)
                                  Container(
                                    width: 8,
                                    height: 8,
                                    margin: const EdgeInsetsDirectional.only(
                                        end: 6),
                                    decoration: BoxDecoration(
                                        color: theme.colorScheme.error,
                                        shape: BoxShape.circle),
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
                                    padding: const EdgeInsetsDirectional.only(
                                        start: 6),
                                    child: Icon(Icons.lock_outline,
                                        size: 16,
                                        semanticLabel:
                                            SessionUiLabels.locked(rtl),
                                        key: const Key(
                                            'sessionRoomHeaderLocked')),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        key: const Key('sessionRoomLeave'),
                        style: TextButton.styleFrom(
                            minimumSize: const Size(48, 48)),
                        onPressed: state.isDeparting ? null : onLeave,
                        child: Text(SessionUiLabels.leaveAction(rtl)),
                      ),
                    ],
                  ),
                ),
              ),
              if (state.isDeparting)
                Semantics(
                  liveRegion: true,
                  label: SessionUiLabels.waitingForServer(rtl),
                  child: const LinearProgressIndicator(
                      key: Key('sessionRoomDeparting')),
                ),
            ],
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
      SessionRoomStatus.error when state.isTooEarly => (
          Icons.schedule,
          SessionUiLabels.tooEarlyTitle(rtl),
          SessionUiLabels.tooEarlyDetail(rtl),
          <Widget>[_leaveButton(rtl)],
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
