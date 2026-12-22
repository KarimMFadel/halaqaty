import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

/// This person's own microphone button, with the reason when it is off and
/// they need to know why (XF-005).
class MicrophoneControl extends StatelessWidget {
  const MicrophoneControl({
    super.key,
    required this.state,
    required this.rtl,
    required this.maxNoticeHeight,
    required this.onOpen,
    required this.onClose,
    required this.onOpenSettings,
    this.highlighted = false,
    this.iconOnly = false,
    this.saysHeard = true,
  });

  final SessionRoomState state;
  final bool rtl;

  /// A notice longer than this, with very large text, scrolls.
  final double maxNoticeHeight;
  final VoidCallback onOpen;
  final VoidCallback onClose;
  final VoidCallback onOpenSettings;

  /// The student's chosen turn waits for this microphone. It stands out,
  /// and still opens only when they press it (FR-018).
  final bool highlighted;

  /// Shows the state as an icon, its words kept for the screen reader and the
  /// tooltip. Used only while typing with very large text, where the words
  /// would leave no room for the chat.
  final bool iconOnly;

  /// Says under an open microphone that everyone hears this person. Off in
  /// a dialog, which covers the room only for a moment.
  final bool saysHeard;

  @override
  Widget build(BuildContext context) {
    final isOn = state.isMicrophoneOn;
    // An open microphone can always close (FR-019). It opens only in a
    // connected room, and not during a voice message.
    final isEnabled = !state.isMicrophonePending &&
        (isOn ||
            (state.status == SessionRoomStatus.connected &&
                !state.isVoiceBusy));
    final icon = Icon(isOn ? Icons.mic : Icons.mic_off);
    final label = Text(
      SessionUiLabels.microphoneAction(isOn: isOn, rtl: rtl),
      textAlign: TextAlign.center,
    );
    const key = Key('sessionRoomMicrophone');
    const minimumSize = Size(48, 48);
    final notice = state.microphoneNotice;
    final words = isOn
        ? '${SessionUiLabels.everyoneHears(rtl)}. '
            '${SessionUiLabels.microphoneAction(isOn: isOn, rtl: rtl)}'
        : SessionUiLabels.microphoneAction(isOn: isOn, rtl: rtl);
    final onPressed = isEnabled ? (isOn ? onClose : onOpen) : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment:
          iconOnly ? CrossAxisAlignment.start : CrossAxisAlignment.stretch,
      children: [
        if (iconOnly)
          Semantics(
            label: words,
            button: true,
            excludeSemantics: true,
            onTap: onPressed,
            child: isOn || highlighted
                ? IconButton.filled(
                    key: key,
                    tooltip: words,
                    onPressed: onPressed,
                    icon: icon,
                  )
                : IconButton.outlined(
                    key: key,
                    tooltip: words,
                    onPressed: onPressed,
                    icon: icon,
                  ),
          )
        else if (isOn)
          FilledButton.icon(
            key: key,
            style: FilledButton.styleFrom(minimumSize: minimumSize),
            onPressed: isEnabled ? onClose : null,
            icon: icon,
            label: label,
          )
        else if (highlighted)
          FilledButton.icon(
            key: key,
            style: FilledButton.styleFrom(minimumSize: minimumSize),
            onPressed: isEnabled ? onOpen : null,
            icon: icon,
            label: label,
          )
        else
          OutlinedButton.icon(
            key: key,
            style: OutlinedButton.styleFrom(minimumSize: minimumSize),
            onPressed: isEnabled ? onOpen : null,
            icon: icon,
            label: label,
          ),
        // With the keyboard up the words would push the bar off screen;
        // the tooltip and the screen reader still say them.
        if (isOn &&
            saysHeard &&
            !iconOnly &&
            notice == null &&
            MediaQuery.viewInsetsOf(context).bottom == 0)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              SessionUiLabels.everyoneHears(rtl),
              key: const Key('sessionRoomMicrophoneHeard'),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        if (notice != null)
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxNoticeHeight),
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(top: 4),
              child: Column(
                children: [
                  Semantics(
                    container: true,
                    liveRegion: true,
                    child: Text(
                      SessionUiLabels.microphoneNotice(notice, rtl),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                  if (notice == MicrophoneNotice.permissionPermanentlyDenied)
                    TextButton(
                      key: const Key('sessionRoomMicrophoneSettings'),
                      style: TextButton.styleFrom(minimumSize: minimumSize),
                      onPressed: onOpenSettings,
                      child: Text(
                          rtl ? SessionUiLabels.openSettings : 'Open settings'),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
