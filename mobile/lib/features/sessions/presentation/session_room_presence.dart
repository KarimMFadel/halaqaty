import 'dart:async';

import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

/// Ties live audio to the room being on screen (XF-005): going back or losing
/// the screen leaves the session, and covering the room or sending the app to the
/// background closes the microphone.
class SessionRoomPresence extends StatefulWidget {
  const SessionRoomPresence({
    super.key,
    required this.controller,
    required this.child,
  });

  final SessionRoomController controller;
  final Widget child;

  @override
  State<SessionRoomPresence> createState() => _SessionRoomPresenceState();
}

class _SessionRoomPresenceState extends State<SessionRoomPresence> {
  bool _wasPopped = false;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Not onInactive: a permission prompt or the notification shade only makes
    // the app inactive, with the room still on screen.
    _lifecycle = AppLifecycleListener(
        onHide: () => closeMicrophoneForCover(context, widget.controller));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Tickers stop for a room hidden by any full-screen route or another tab,
    // but not under a dialog, where the microphone button is still visible.
    if (TickerMode.valuesOf(context).enabled) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) closeMicrophoneForCover(context, widget.controller);
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    // Covers removal without a pop, such as opening a notification. Deferred
    // because providers cannot change while the tree is being torn down.
    if (!_wasPopped) scheduleMicrotask(widget.controller.leave);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) return;
          _wasPopped = true;
          unawaited(widget.controller.leave());
        },
        child: widget.child,
      );
}

/// Closes an open or opening microphone before the room is hidden and says so
/// on whatever screen comes next.
void closeMicrophoneForCover(
    BuildContext context, SessionRoomController controller) {
  if (!controller.isMicrophoneActive) return;
  final rtl = Directionality.of(context) == TextDirection.rtl;
  unawaited(controller.closeMicrophone());
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      key: const Key('sessionMicrophoneClosedSnackBar'),
      behavior: SnackBarBehavior.floating,
      content: Text(rtl
          ? SessionUiLabels.microphoneClosedOutsideRoom
          : 'Your microphone was turned off because you left the session '
              'screen. You can still listen.'),
    ));
}
