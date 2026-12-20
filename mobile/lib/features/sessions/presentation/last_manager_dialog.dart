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
  BuildContext? dialog;
  void close([_Choice? choice]) {
    final context = dialog;
    if (context != null &&
        context.mounted &&
        ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop(choice);
    }
  }

  // The question is pointless once the session ended some other way.
  final stopListening = controller.addListener((state) {
    if (state.status == SessionRoomStatus.ended) close();
  }, fireImmediately: false);
  final choice = await showDialog<_Choice>(
    context: context,
    builder: (context) {
      dialog = context;
      final scheme = Theme.of(context).colorScheme;
      return RoomDialog(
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
          FilledButton(
            key: const Key('lastManagerEndForEveryone'),
            style: FilledButton.styleFrom(
                backgroundColor: scheme.error, foregroundColor: scheme.onError),
            onPressed: () => close(_Choice.endForEveryone),
            child: Text(SessionUiLabels.endForEveryone(rtl)),
          ),
        ],
      );
    },
  );
  stopListening();
  if (choice == _Choice.endForEveryone) await controller.endSession();
  return choice == _Choice.leaveOnly;
}
