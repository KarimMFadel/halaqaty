import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

/// What came of a press on the session's notification, above a dialog that
/// covers the room, so that nobody recites unheard behind it (F-020 FR-017a).
/// It goes away by itself, and touches pass through it.
class PressResult extends ConsumerStatefulWidget {
  const PressResult({super.key, required this.sessionId, required this.onDone});

  final String sessionId;
  final VoidCallback onDone;

  @override
  ConsumerState<PressResult> createState() => _PressResultState();
}

class _PressResultState extends ConsumerState<PressResult> {
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final room = ref.watch(sessionRoomControllerProvider(widget.sessionId));
    final rtl = Directionality.of(context) == TextDirection.rtl;
    if (!room.isMicrophonePending) {
      _timer ??=
          Timer(SessionRoomController.closedNoticeShownFor, widget.onDone);
    }
    final notice = room.microphoneNotice;
    if (notice == null && (room.isMicrophonePending || !room.isMicrophoneOn)) {
      return const SizedBox.shrink();
    }
    final text = notice == null
        ? SessionUiLabels.everyoneHears(rtl)
        : SessionUiLabels.microphoneNotice(notice, rtl);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return IgnorePointer(
      child: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Material(
              key: const Key('noticePressResult'),
              color: scheme.inverseSurface,
              elevation: 6,
              borderRadius: BorderRadius.circular(16),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ExcludeSemantics(
                      child: Icon(
                          room.isMicrophoneOn ? Icons.mic : Icons.mic_off,
                          color: scheme.onInverseSurface),
                    ),
                    const SizedBox(width: 12),
                    Flexible(
                      child: Semantics(
                        container: true,
                        // The room announces an open microphone itself.
                        liveRegion: notice != null,
                        child: Text(text,
                            style: theme.textTheme.bodyMedium
                                ?.copyWith(color: scheme.onInverseSurface)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
