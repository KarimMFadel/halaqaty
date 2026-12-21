import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/floating_menu_field.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/last_manager_dialog.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

/// The room screens that are open, including covered ones.
final _openRoomsProvider = Provider<Set<_SessionRoomPresenceState>>((_) => {});

/// Tells whether the person is in a live room, so that nothing else takes them
/// out of it or hides its requests to speak.
final isInLiveRoomProvider = Provider<bool Function()>((ref) {
  final openRooms = ref.watch(_openRoomsProvider);
  return () => openRooms.any((room) => room.widget.controller.isInLiveSession);
});

/// Ties live audio to the room being on screen (XF-005): going back or losing
/// the screen leaves the session, and covering the room or sending the app to the
/// background closes the microphone.
class SessionRoomPresence extends ConsumerStatefulWidget {
  const SessionRoomPresence({
    super.key,
    required this.sessionId,
    required this.controller,
    required this.managesRoom,
    required this.child,
  });

  final String sessionId;
  final SessionRoomController controller;

  /// Whether this person runs the open room, so going back first checks if
  /// they would leave it without a teacher or supervisor.
  final bool managesRoom;
  final Widget child;

  @override
  ConsumerState<SessionRoomPresence> createState() =>
      _SessionRoomPresenceState();
}

class _SessionRoomPresenceState extends ConsumerState<SessionRoomPresence> {
  bool _wasPopped = false;
  late final AppLifecycleListener _lifecycle;
  late final Set<_SessionRoomPresenceState> _openRooms;

  @override
  void initState() {
    super.initState();
    _openRooms = ref.read(_openRoomsProvider)..add(this);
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
    _openRooms.remove(this);
    _lifecycle.dispose();
    // Covers removal without a pop, such as opening a notification. Deferred
    // because providers cannot change while the tree is being torn down.
    if (!_wasPopped) scheduleMicrotask(widget.controller.leave);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !widget.managesRoom,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) {
            if (FloatingMenuField.takesBack) return;
            unawaited(_checkThenPop());
            return;
          }
          _wasPopped = true;
          unawaited(widget.controller.leave());
        },
        child: widget.child,
      );

  Future<void> _checkThenPop() async {
    final mayLeave = await confirmManagerLeaving(
        context, widget.sessionId, widget.controller);
    if (mayLeave && mounted) Navigator.of(context).pop();
  }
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
