import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

/// What came of a press on the session's notification, above everything on
/// screen, so that nobody recites unheard behind a dialog (F-020 FR-017a). It
/// goes away by itself.
class PressResult extends ConsumerStatefulWidget {
  const PressResult({
    super.key,
    required this.sessionId,
    required this.opens,
    required this.onDone,
  });

  final String sessionId;

  /// Whether the press opened the microphone, or closed it.
  final bool opens;
  final VoidCallback onDone;

  @override
  ConsumerState<PressResult> createState() => _PressResultState();
}

class _PressResultState extends ConsumerState<PressResult> {
  /// Long enough to read with large text or to hear from a screen reader.
  static const _shownFor = Duration(seconds: 8);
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
      _timer ??= Timer(_shownFor, widget.onDone);
    }
    final notice = room.microphoneNotice;
    final text = room.isMicrophoneOn && !room.isMicrophonePending
        ? SessionUiLabels.everyoneHears(rtl)
        : notice != null
            ? SessionUiLabels.microphoneNotice(notice, rtl)
            : room.isMicrophonePending
                ? null
                : SessionUiLabels.microphoneClosed(rtl);
    if (text == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SafeArea(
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
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ExcludeSemantics(
                    child: Icon(room.isMicrophoneOn ? Icons.mic : Icons.mic_off,
                        color: scheme.onInverseSurface),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Semantics(
                      container: true,
                      liveRegion: true,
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
    );
  }
}
