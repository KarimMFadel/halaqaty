import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:halaqaty_mobile/core/design/logo_pen.dart';
import 'package:halaqaty_mobile/core/design/wait_stages.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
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
    final scheme = theme.colorScheme;
    final present = state.participants.where((p) => p.isCurrentlyPresent);
    final live = state.status == SessionRoomStatus.connected;
    final status = switch (state.status) {
      SessionRoomStatus.connected =>
        SessionUiLabels.livePresent(present.length, rtl),
      // The body says what happened to the connection.
      _ => SessionUiLabels.presentCount(present.length, rtl),
    };
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: _stageOverlay,
      // The header can end between two pixels, where the page behind showed
      // as a thin line above the stage. The shadow covers that line.
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.stage,
          boxShadow: [
            BoxShadow(color: scheme.stage, offset: const Offset(0, 1)),
          ],
        ),
        child: Material(
          key: const Key('sessionRoomHeader'),
          color: scheme.stage,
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
                        start: 16, end: 16, top: 8, bottom: 8),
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
                                  style: theme.textTheme.titleMedium?.copyWith(
                                      fontSize: 17,
                                      height: 1.4,
                                      color: scheme.onStage),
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
                                          color: scheme.stageNow,
                                          shape: BoxShape.circle),
                                    ),
                                  Flexible(
                                    child: Text(
                                      status,
                                      key: const Key('sessionRoomHeaderStatus'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                              fontSize: 13,
                                              color: scheme.onStageMuted),
                                    ),
                                  ),
                                  if (state.isLocked)
                                    Padding(
                                      padding: const EdgeInsetsDirectional.only(
                                          start: 6),
                                      child: Icon(Icons.lock_outline,
                                          size: 16,
                                          color: scheme.onStageMuted,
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
                        const SizedBox(width: 8),
                        OutlinedButton(
                          key: const Key('sessionRoomLeave'),
                          style: _stageOutline(scheme),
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
      ),
    );
  }
}

/// Status bar icons that read on the stage, which is dark in both themes.
const _stageOverlay = SystemUiOverlayStyle.light;

ButtonStyle _stageOutline(ColorScheme scheme) => OutlinedButton.styleFrom(
      minimumSize: const Size(48, 48),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      foregroundColor: scheme.onStage,
      disabledForegroundColor: scheme.onStage.withValues(alpha: 0.55),
    ).copyWith(
      // Thicker with the keyboard's focus.
      side: WidgetStateProperty.resolveWith((states) => BorderSide(
          color: scheme.onStage,
          width: states.contains(WidgetState.focused) ? 3 : 1)),
    );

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
    required this.isStaff,
  });

  final String? circleName;
  final SessionRoomState state;
  final bool canStart;

  /// Whether an ended session opens its summary instead of one's attendance.
  final bool isStaff;
  final VoidCallback onEnter;
  final VoidCallback onRetry;
  final VoidCallback onLeave;
  final VoidCallback onReviewAttendance;

  bool get _isEntering =>
      state.status == SessionRoomStatus.loading ||
      state.status == SessionRoomStatus.connected;

  @override
  Widget build(BuildContext context) => _isEntering
      ? WaitStages(first: WaitStage.words, builder: _page)
      : _page(context, WaitStage.blank);

  Widget _page(BuildContext context, WaitStage stage) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final filled = FilledButton.styleFrom(
        backgroundColor: scheme.stageNow, foregroundColor: scheme.onStageNow);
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
              style: filled,
              onPressed: onEnter,
              child: Text(canStart
                  ? (rtl ? SessionUiLabels.start : 'Start session')
                  : (rtl ? SessionUiLabels.join : 'Join')),
            ),
          ],
        ),
      SessionRoomStatus.loading || SessionRoomStatus.connected => (
          null,
          switch (stage) {
            WaitStage.verySlow => SessionUiLabels.enteringStill(rtl),
            WaitStage.slow => SessionUiLabels.enteringSlow(rtl),
            _ => SessionUiLabels.entering(rtl),
          },
          SessionUiLabels.microphoneIsOff(rtl),
          <Widget>[
            if (stage == WaitStage.verySlow)
              _leaveButton(rtl, scheme, label: SessionUiLabels.goBack(rtl)),
          ],
        ),
      SessionRoomStatus.error when state.isTooEarly => (
          Icons.schedule,
          SessionUiLabels.tooEarlyTitle(rtl),
          SessionUiLabels.tooEarlyDetail(rtl),
          <Widget>[_leaveButton(rtl, scheme)],
        ),
      SessionRoomStatus.error when state.isRemoved => (
          Icons.person_off_outlined,
          SessionUiLabels.removedTitle(rtl),
          SessionUiLabels.removedDetail(rtl),
          <Widget>[_leaveButton(rtl, scheme)],
        ),
      SessionRoomStatus.error when state.isEntryTimedOut && !terminal => (
          Icons.error_outline,
          SessionUiLabels.somethingWrongTitle(rtl),
          SessionUiLabels.somethingWrongDetail(rtl),
          <Widget>[_retryButton(rtl, filled), _leaveButton(rtl, scheme)],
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
            if (!terminal) _retryButton(rtl, filled),
            _leaveButton(rtl, scheme),
          ],
        ),
      SessionRoomStatus.ended => (
          Icons.check_circle_outline,
          rtl ? SessionUiLabels.sessionEnded : 'Session ended',
          state.isModerator ? SessionUiLabels.endedForManager(rtl) : '',
          <Widget>[
            OutlinedButton(
              key: const Key('sessionReviewAttendance'),
              style: _stageOutline(scheme),
              onPressed: onReviewAttendance,
              child: Text(isStaff
                  ? (rtl ? 'ملخص الجلسة' : 'Session summary')
                  : (rtl ? 'مراجعة الحضور' : 'Review attendance')),
            ),
          ],
        ),
    };
    return Scaffold(
      backgroundColor: scheme.stage,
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
        backgroundColor: scheme.stage,
        foregroundColor: scheme.onStage,
        systemOverlayStyle: _stageOverlay,
        titleTextStyle:
            theme.appBarTheme.titleTextStyle?.copyWith(color: scheme.onStage),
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
                  Center(
                    child: Container(
                      width: 96,
                      height: 96,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: scheme.stageSeat,
                        border: Border.all(color: scheme.stageRing, width: 2),
                      ),
                      child: icon == null
                          ? LogoPen(
                              size: 60,
                              colors: LogoPenColors.seat(scheme),
                              startsComplete: LogoPen.continuesLastWait(),
                            )
                          : ExcludeSemantics(
                              child:
                                  Icon(icon, size: 40, color: scheme.onStage)),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Semantics(
                    container: true,
                    liveRegion: true,
                    label: heading,
                    child: ExcludeSemantics(
                      child: Text(heading,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleLarge
                              ?.copyWith(color: scheme.onStage)),
                    ),
                  ),
                  if (detail.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(detail,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(color: scheme.onStageMuted)),
                  ],
                  if (state.status == SessionRoomStatus.idle) ...[
                    const SizedBox(height: 4),
                    Text(rtl ? SessionUiLabels.audioOnly : 'Audio-only session',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(color: scheme.onStageMuted)),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _retryButton(bool rtl, ButtonStyle style) => FilledButton(
        key: const Key('sessionRoomRetry'),
        style: style,
        onPressed: onRetry,
        child: Text(rtl ? SessionUiLabels.retry : 'Retry'),
      );

  Widget _leaveButton(bool rtl, ColorScheme scheme, {String? label}) =>
      OutlinedButton(
        key: const Key('sessionRoomLeave'),
        style: _stageOutline(scheme),
        onPressed: onLeave,
        child: Text(label ?? SessionUiLabels.leaveAction(rtl)),
      );
}
