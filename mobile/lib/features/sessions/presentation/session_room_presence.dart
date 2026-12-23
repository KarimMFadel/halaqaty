import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/audio/voice_gate.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/floating_menu_field.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room/leave_questions.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room/room_views.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

/// The room screens that are open, including covered ones.
final _openRoomsProvider = Provider<Set<_SessionRoomPresenceState>>((_) => {});

/// Tells whether the person is in a live room, so that nothing opens a second.
final isInLiveRoomProvider = Provider<bool Function()>((ref) {
  final openRooms = ref.watch(_openRoomsProvider);
  return () => openRooms.any((room) => room._isLive);
});

/// Asks to leave the live room, if there is one, before something else takes
/// its place. Returns whether the way is clear. A room of [aboutSessionId]
/// stays without a question, because the person is already where they want.
final leaveLiveRoomProvider =
    Provider<Future<bool> Function({String? aboutSessionId})>((ref) {
  final openRooms = ref.watch(_openRoomsProvider);
  return ({aboutSessionId}) async {
    for (final room in openRooms.where((room) => room._isLive).toList()) {
      if (room.widget.sessionId == aboutSessionId) return false;
      if (!await room.requestLeave()) return false;
    }
    return true;
  };
});

/// Ties live audio to the room being on screen (XF-005): going back or losing
/// the screen leaves the session, and covering the room closes the microphone.
/// Locking the phone or changing app does not (FR-017a).
class SessionRoomPresence extends ConsumerStatefulWidget {
  const SessionRoomPresence({
    super.key,
    required this.sessionId,
    required this.controller,
    required this.asksBeforeLeaving,
    required this.child,
  });

  final String sessionId;
  final SessionRoomController controller;

  final bool asksBeforeLeaving;
  final Widget child;

  /// Leaves the room around [context], after asking when it is open.
  static Future<bool> requestLeave(BuildContext context) => context
      .findAncestorStateOfType<_SessionRoomPresenceState>()!
      .requestLeave();

  @override
  ConsumerState<SessionRoomPresence> createState() =>
      _SessionRoomPresenceState();
}

class _SessionRoomPresenceState extends ConsumerState<SessionRoomPresence> {
  bool _wasPopped = false;

  /// The request being answered, shared by Leave, Back and a tapped notice.
  Future<bool>? _leaving;
  late final AppLifecycleListener _lifecycle;
  late final Set<_SessionRoomPresenceState> _openRooms;
  late final VoiceGate _voice;
  late final VoidCallback _leaveVoice;

  @override
  void initState() {
    super.initState();
    _openRooms = ref.read(_openRoomsProvider)..add(this);
    // Not onInactive: a permission prompt or the notification shade only makes
    // the app inactive, with the room still on screen.
    _lifecycle = AppLifecycleListener(
        onShow: widget.controller.appShown,
        onHide: () {
          // FR-017a: an open microphone stays open while the phone is locked,
          // unless the phone would cut it off without saying so.
          if (widget.controller.keepsMicrophoneWhenHidden) return;
          closeMicrophoneForCover(context, widget.controller);
        });
    // A voice message in this room's chat closes the microphone first and
    // keeps it shut until it ends (FR-017).
    _voice = ref.read(voiceGateProvider)..addListener(_followVoice);
    _leaveVoice = _voice.register(widget.controller.closeMicrophoneForVoice);
    // Providers cannot change while this is being built.
    if (_voice.isBusy) scheduleMicrotask(_followVoice);
  }

  void _followVoice() {
    if (mounted) widget.controller.setVoiceBusy(_voice.isBusy);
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
    _leaveVoice();
    _voice.removeListener(_followVoice);
    // Covers removal without a pop, such as opening a notification. Deferred
    // because providers cannot change while the tree is being torn down.
    if (!_wasPopped) scheduleMicrotask(widget.controller.leave);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !widget.asksBeforeLeaving,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) {
            if (FloatingMenuField.takesBack) return;
            // FR-004: chat or people return to the turn before any question.
            if (roomBackClosesView(ref, widget.sessionId)) return;
            unawaited(requestLeave());
            return;
          }
          _wasPopped = true;
          unawaited(widget.controller.leave());
        },
        child: widget.child,
      );

  bool get _isLive =>
      widget.controller.isInLiveSession || widget.controller.asksBeforeLeaving;

  /// Asks when the room is open, then closes it with whatever covers it.
  /// Returns whether the room is gone.
  Future<bool> requestLeave() =>
      _leaving ??= _leave().whenComplete(() => _leaving = null);

  Future<bool> _leave() async {
    if (widget.controller.asksBeforeLeaving &&
        !await confirmLeaving(context, widget.sessionId, widget.controller)) {
      return false;
    }
    if (!mounted) return true;
    final room = ModalRoute.of(context);
    Navigator.of(context)
      ..popUntil((route) => route == room)
      ..pop();
    return true;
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
