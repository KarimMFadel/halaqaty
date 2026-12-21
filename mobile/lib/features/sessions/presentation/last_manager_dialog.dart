import 'dart:async';

import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room_dialog.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

enum _Choice { endForEveryone, leaveOnly }

/// Asks the last present teacher or supervisor whether to end the session for
/// everyone. Returns whether this person should leave now; ending keeps them
/// on the room, which then shows that the session ended.
Future<bool> confirmManagerLeaving(BuildContext context, String sessionId,
    SessionRoomController controller) async {
  final others = await controller.othersLeftWithoutManager();
  // Left, or covered by another screen, while the server was answering.
  if (!context.mounted || ModalRoute.of(context)?.isCurrent != true) {
    return false;
  }
  if (others == null) return true;
  final rtl = Directionality.of(context) == TextDirection.rtl;
  final choice = await _askWhileOpen<_Choice>(
    context,
    controller,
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

/// Asks before the End session button ends the session for everyone.
Future<void> confirmEndingSession(BuildContext context, String sessionId,
    SessionRoomController controller, int presentStudents) async {
  final rtl = Directionality.of(context) == TextDirection.rtl;
  final confirmed = await _askWhileOpen<bool>(
    context,
    controller,
    (close) => RoomDialog(
      key: const Key('endSessionDialog'),
      sessionId: sessionId,
      title: SessionUiLabels.endSessionTitle(rtl),
      slivers: [
        SliverToBoxAdapter(
          child: Text(SessionUiLabels.endSessionMessage(presentStudents, rtl)),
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
    Widget Function(void Function([T? choice]) close) build) async {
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
    builder: (context) {
      dialog = context;
      return build(close);
    },
  );
  stopListening();
  return choice;
}
