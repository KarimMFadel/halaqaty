import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/audio/live_room_service.dart';
import 'package:halaqaty_mobile/core/audio/voice_gate.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/floating_menu_field.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/microphone_disclosure_dialog.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room/leave_questions.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room/press_result.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room/room_views.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room_dialog.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

/// The room screens that are open, including covered ones.
final _openRoomsProvider = Provider<Set<_SessionRoomPresenceState>>((_) => {});

/// Tells whether the person is in a live room, so that nothing opens a second.
final isInLiveRoomProvider = Provider<bool Function()>((ref) {
  final openRooms = ref.watch(_openRoomsProvider);
  return () => openRooms.any((room) => room._isLive);
});

/// Tells whether a room screen is open, also before joining and after the end.
final isRoomScreenOpenProvider = Provider<bool Function()>((ref) {
  final openRooms = ref.watch(_openRoomsProvider);
  return () => openRooms.isNotEmpty;
});

final _roomClosingsProvider = Provider<StreamController<void>>((ref) {
  final closings = StreamController<void>.broadcast();
  ref.onDispose(closings.close);
  return closings;
});

/// Tells each time a room screen has closed.
final roomScreenClosedProvider =
    Provider<Stream<void>>((ref) => ref.watch(_roomClosingsProvider).stream);

/// Asks to leave the live room, if there is one, before something else takes
/// its place. Returns whether the way is clear. A room of [aboutSessionId]
/// stays, and comes back on screen without a question, because it is where the
/// person wants to go.
final leaveLiveRoomProvider =
    Provider<Future<bool> Function({String? aboutSessionId})>((ref) {
  final openRooms = ref.watch(_openRoomsProvider);
  return ({aboutSessionId}) async {
    for (final room in openRooms.where((room) => room._isLive).toList()) {
      if (room.widget.sessionId == aboutSessionId) {
        await room.returnToRoom();
        return false;
      }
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
  late final StreamController<void> _roomClosings;
  late final VoiceGate _voice;
  late final VoidCallback _leaveVoice;
  late final StreamSubscription<LiveRoomCommand> _presses;
  OverlayEntry? _pressResult;

  /// A press on the notification waits for the microphone disclosure.
  bool _pressAwaitsAnswer = false;

  @override
  void initState() {
    super.initState();
    _openRooms = ref.read(_openRoomsProvider)..add(this);
    _roomClosings = ref.read(_roomClosingsProvider);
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
    _presses = widget.controller.noticePresses
        .listen((command) => unawaited(_applyPress(command)));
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

  /// A press on this session's notification: the session page first, then the
  /// microphone, once (FR-017a). Leaving a page above it open drops the press.
  Future<void> _applyPress(LiveRoomCommand command) async {
    if (!await returnToRoom() || !mounted) return;
    if (command == LiveRoomCommand.show) return;
    if (_hidesMicrophone) _showPressResult();
    SessionRoomState room() =>
        ref.read(sessionRoomControllerProvider(widget.sessionId));
    final before = room().microphoneNotice;
    if (command == LiveRoomCommand.close) {
      await widget.controller.closeMicrophone(fromNotification: true);
      return;
    }
    await widget.controller.openMicrophone(fromNotification: true);
    if (!mounted) return;
    _pressAwaitsAnswer = room().asksMicrophoneDisclosure;
    final notice = room().microphoneNotice;
    if (room().isMicrophoneOn) {
      _announce(SessionUiLabels.everyoneHears);
    } else if (notice == before &&
        (notice == MicrophoneNotice.refusedOffline ||
            notice == MicrophoneNotice.refusedVoiceMessage)) {
      // The same words still on screen say nothing to a screen reader. Other
      // reasons come after "opening", so they are new again.
      _announce((rtl) => SessionUiLabels.microphoneNotice(notice!, rtl));
    }
  }

  /// The room and its own dialogs say what came of the microphone. Any other
  /// dialog hides that.
  bool get _hidesMicrophone {
    final top = _topRoute(Navigator.of(context));
    return top != ModalRoute.of(context) &&
        top?.settings.name != RoomDialog.routeName;
  }

  /// FR-076: every way to open the microphone passes here the first time.
  Future<void> _askToUseMicrophone() async {
    final agreed = await askToUseMicrophone(context, widget.sessionId);
    if (!mounted) return;
    if (agreed && _hidesMicrophone) _showPressResult();
    final wasPressed = _pressAwaitsAnswer;
    _pressAwaitsAnswer = false;
    await widget.controller.answerMicrophoneDisclosure(agreed: agreed);
    if (!mounted || !wasPressed) return;
    if (ref
        .read(sessionRoomControllerProvider(widget.sessionId))
        .isMicrophoneOn) {
      _announce(SessionUiLabels.everyoneHears);
    }
  }

  void _announce(String Function(bool rtl) words) {
    final direction = Directionality.of(context);
    unawaited(SemanticsService.sendAnnouncement(
        View.of(context), words(direction == TextDirection.rtl), direction));
  }

  void _showPressResult() {
    _hidePressResult();
    final key = UniqueKey();
    final entry = OverlayEntry(
        builder: (_) => PressResult(
            key: key, sessionId: widget.sessionId, onDone: _hidePressResult));
    _pressResult = entry;
    Overlay.of(context, rootOverlay: true).insert(entry);
  }

  void _hidePressResult() {
    _pressResult
      ?..remove()
      ..dispose();
    _pressResult = null;
  }

  /// Tickers stop for a room hidden by any full-screen route or another tab,
  /// but not under a dialog, where the microphone button is still visible.
  bool get _isUnderPage => mounted && !TickerMode.valuesOf(context).enabled;

  static Route<dynamic>? _topRoute(NavigatorState navigator) {
    Route<dynamic>? top;
    navigator.popUntil((route) {
      top = route;
      return true;
    });
    return top;
  }

  /// Closes a full page that covers the room, through its own Back handling.
  /// A dialog over the room stays, with what was typed in it. Returns whether
  /// the room is on screen.
  Future<bool> returnToRoom() async {
    final navigator = Navigator.of(context);
    final room = ModalRoute.of(context);
    while (_isUnderPage) {
      final top = _topRoute(navigator);
      if (top == room) return false;
      await navigator.maybePop();
      if (top?.isActive ?? false) return false;
      await WidgetsBinding.instance.endOfFrame;
    }
    return mounted;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_isUnderPage) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) closeMicrophoneForCover(context, widget.controller);
    });
  }

  @override
  void dispose() {
    _openRooms.remove(this);
    // Closed already when the whole app goes away.
    if (!_roomClosings.isClosed) _roomClosings.add(null);
    _lifecycle.dispose();
    unawaited(_presses.cancel());
    _hidePressResult();
    _leaveVoice();
    _voice.removeListener(_followVoice);
    // Covers removal without a pop, such as opening a notification. Deferred
    // because providers cannot change while the tree is being torn down.
    if (!_wasPopped) scheduleMicrotask(widget.controller.leave);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
        sessionRoomControllerProvider(widget.sessionId)
            .select((room) => room.asksMicrophoneDisclosure), (_, asks) {
      if (asks) unawaited(_askToUseMicrophone());
    });
    return PopScope(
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
  }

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
