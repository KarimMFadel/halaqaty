import 'dart:async';
import 'dart:ui' show SemanticsRole;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/deleted_user.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room_dialog.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

enum _Choice { endForEveryone, leaveOnly }

/// Asks once before leaving an open session, choosing the question by who
/// would stay. Returns whether this person leaves now; ending the session keeps
/// them on the room, which then shows that it ended.
Future<bool> confirmLeaving(BuildContext context, String sessionId,
    SessionRoomController controller) async {
  final isManager = controller.isModerator;
  var others = await controller.othersIfLastManager();
  // The session, or the sign-in, can end while the server answers.
  if (!context.mounted ||
      !controller.mounted ||
      !controller.asksBeforeLeaving) {
    return false;
  }
  if (others == null) {
    final choice =
        await _askToLeave(context, sessionId, controller, canEnd: isManager);
    if (!context.mounted) return false;
    if (choice == _Choice.endForEveryone) {
      await confirmEndingSession(context, sessionId, controller);
      return false;
    }
    if (choice == null) return false;
    if (!isManager) return true;
    others = await controller.othersLeftWithoutManager();
    if (!context.mounted) return false;
    if (others == null) return true;
  }
  return _askLastManager(context, sessionId, controller, others);
}

/// Another teacher or supervisor who is present, teachers first.
String? _otherManager(BuildContext context, String sessionId) {
  final room = ProviderScope.containerOf(context, listen: false)
      .read(sessionRoomControllerProvider(sessionId));
  for (final role in [CircleRole.teacher, CircleRole.supervisor]) {
    for (final person in room.participants) {
      if (person.role == role &&
          person.isCurrentlyPresent &&
          person.userId != room.currentUserId &&
          person.displayName != null) {
        return person.displayName;
      }
    }
  }
  return null;
}

/// A small menu at the top, clear of the microphone at the bottom.
Future<_Choice?> _askToLeave(
    BuildContext context, String sessionId, SessionRoomController controller,
    {required bool canEnd}) {
  final rtl = Directionality.of(context) == TextDirection.rtl;
  final error = Theme.of(context).colorScheme.error;
  final muted = Theme.of(context).colorScheme.onSurfaceVariant;
  final staying = canEnd ? _otherManager(context, sessionId) : null;
  Widget option(Key key, String label, VoidCallback onPressed,
          {Color? color, bool autofocus = false, String? detail}) =>
      TextButton(
        key: key,
        autofocus: autofocus,
        style: TextButton.styleFrom(
          foregroundColor: color,
          minimumSize: const Size.fromHeight(48),
          alignment: AlignmentDirectional.centerStart,
        ),
        onPressed: onPressed,
        child: detail == null
            ? Text(label)
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label),
                  Text(detail,
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: muted)),
                ],
              ),
      );
  return _askWhileOpen<_Choice>(
    context,
    controller,
    barrierColor: Colors.transparent,
    (close) => Dialog(
      key: const Key('leaveQuestion'),
      semanticsRole: SemanticsRole.alertDialog,
      alignment: AlignmentDirectional.topEnd,
      insetPadding: const EdgeInsets.fromLTRB(12, kToolbarHeight, 12, 12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 300),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(SessionUiLabels.leaveQuestion(rtl),
                    style: Theme.of(context).textTheme.titleSmall),
              ),
              option(const Key('leaveQuestionStay'),
                  SessionUiLabels.stayInCircle(rtl), close,
                  autofocus: true),
              option(
                  const Key('leaveQuestionLeave'),
                  canEnd
                      ? SessionUiLabels.leaveOnly(rtl)
                      : SessionUiLabels.leaveSession(rtl),
                  () => close(_Choice.leaveOnly),
                  color: canEnd ? null : error,
                  detail: staying == null
                      ? null
                      : SessionUiLabels.continuesWith(
                          localizedPersonName(staying, rtl: rtl), rtl)),
              if (canEnd)
                option(
                    const Key('leaveQuestionEnd'),
                    SessionUiLabels.endForEveryone(rtl),
                    () => close(_Choice.endForEveryone),
                    color: error),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Asks the last present teacher or supervisor whether to end the session for
/// everyone. Returns whether they leave without ending it.
Future<bool> _askLastManager(BuildContext context, String sessionId,
    SessionRoomController controller, int others) async {
  final rtl = Directionality.of(context) == TextDirection.rtl;
  final choice = await _askWhileOpen<_Choice>(
    context,
    controller,
    routeSettings: RoomDialog.routeSettings,
    (close) => RoomDialog(
      key: const Key('lastManagerDialog'),
      sessionId: sessionId,
      title: SessionUiLabels.lastManagerTitle(rtl),
      slivers: [
        SliverToBoxAdapter(
          child: Text(SessionUiLabels.lastManagerMessage(others, rtl)),
        ),
      ],
      actions: [
        TextButton(
          key: const Key('lastManagerStay'),
          onPressed: close,
          child: Text(rtl ? SessionUiLabels.cancel : 'Cancel'),
        ),
        TextButton(
          key: const Key('lastManagerLeaveOnly'),
          onPressed: () => close(_Choice.leaveOnly),
          child: Text(SessionUiLabels.leaveOnly(rtl)),
        ),
        _EndForEveryoneButton(
          key: const Key('lastManagerEndForEveryone'),
          onPressed: () => close(_Choice.endForEveryone),
        ),
      ],
    ),
  );
  if (choice == _Choice.endForEveryone) await controller.endSession();
  return choice == _Choice.leaveOnly;
}

/// Asks before End for everyone, in the Leave menu, ends the session.
Future<void> confirmEndingSession(BuildContext context, String sessionId,
    SessionRoomController controller) async {
  final rtl = Directionality.of(context) == TextDirection.rtl;
  final confirmed = await _askWhileOpen<bool>(
    context,
    controller,
    routeSettings: RoomDialog.routeSettings,
    (close) => RoomDialog(
      key: const Key('endSessionDialog'),
      sessionId: sessionId,
      title: SessionUiLabels.endSessionTitle(rtl),
      slivers: [
        SliverToBoxAdapter(
          child: Text(SessionUiLabels.endSessionMessage(
              controller.presentStudents, rtl)),
        ),
      ],
      actions: [
        TextButton(
          key: const Key('endSessionCancel'),
          onPressed: close,
          child: Text(rtl ? SessionUiLabels.cancel : 'Cancel'),
        ),
        _EndForEveryoneButton(
          key: const Key('endSessionConfirm'),
          onPressed: () => close(true),
        ),
      ],
    ),
  );
  if (confirmed == true) await controller.endSession();
}

class _EndForEveryoneButton extends StatelessWidget {
  const _EndForEveryoneButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FilledButton(
      style: FilledButton.styleFrom(
          backgroundColor: scheme.error, foregroundColor: scheme.onError),
      onPressed: onPressed,
      child: Text(SessionUiLabels.endForEveryone(
          Directionality.of(context) == TextDirection.rtl)),
    );
  }
}

/// Shows a question about an open session and closes it if the session ends
/// some other way, which makes the question pointless.
Future<T?> _askWhileOpen<T>(
    BuildContext context,
    SessionRoomController controller,
    Widget Function(void Function([T? choice]) close) build,
    {Color? barrierColor,
    RouteSettings? routeSettings}) async {
  BuildContext? dialog;
  void close([T? choice]) {
    final context = dialog;
    if (context != null &&
        context.mounted &&
        ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop(choice);
    }
  }

  final stopListening = controller.addListener((state) {
    if (state.status == SessionRoomStatus.ended) close();
  }, fireImmediately: false);
  final choice = await showDialog<T>(
    context: context,
    routeSettings: routeSettings,
    barrierColor: barrierColor,
    builder: (context) {
      dialog = context;
      return build(close);
    },
  );
  stopListening();
  return choice;
}
