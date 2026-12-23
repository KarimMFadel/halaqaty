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
    this.stacked = false,
    this.showsNotice = true,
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

  /// Shows the icon above a short name, as the room's bar does.
  final bool stacked;

  /// Shows the reason under the button. The room shows it with its other
  /// notices instead, and a dialog, which covers those, shows it here.
  final bool showsNotice;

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
    final action = SessionUiLabels.microphoneAction(isOn: isOn, rtl: rtl);
    const key = Key('sessionRoomMicrophone');
    final notice = showsNotice ? state.microphoneNotice : null;
    final words =
        isOn ? '${SessionUiLabels.everyoneHears(rtl)}. $action' : action;
    final scheme = Theme.of(context).colorScheme;
    final waits = highlighted && !isOn && isEnabled;
    final style = ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size(48, stacked ? 64 : 48)),
      padding: stacked
          ? const WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: 4, vertical: 8))
          : null,
      shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
      // Gold, as the student's own card: this is what their turn waits for.
      backgroundColor:
          waits ? WidgetStatePropertyAll(scheme.secondaryContainer) : null,
      foregroundColor:
          waits ? WidgetStatePropertyAll(scheme.onSecondaryContainer) : null,
      side: waits
          ? WidgetStateProperty.resolveWith((states) => BorderSide(
              color: scheme.onSecondaryContainer,
              width: states.contains(WidgetState.focused) ? 4 : 2))
          : null,
    );
    final content = stacked
        ? Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              icon,
              const SizedBox(height: 2),
              Text(
                SessionUiLabels.microphoneShort(isOn: isOn, rtl: rtl),
                semanticsLabel: action,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, height: 1.35),
              ),
            ],
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              icon,
              const SizedBox(width: 8),
              Flexible(child: Text(action, textAlign: TextAlign.center)),
            ],
          );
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
        else if (isOn || highlighted)
          FilledButton(
              key: key, style: style, onPressed: onPressed, child: content)
        else
          OutlinedButton(
              key: key, style: style, onPressed: onPressed, child: content),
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
                    MicrophoneSettingsButton(onPressed: onOpenSettings),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Opens the phone's settings, where a blocked microphone can be allowed.
class MicrophoneSettingsButton extends StatelessWidget {
  const MicrophoneSettingsButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => TextButton(
        key: const Key('sessionRoomMicrophoneSettings'),
        style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
        onPressed: onPressed,
        child: Text(Directionality.of(context) == TextDirection.rtl
            ? SessionUiLabels.openSettings
            : 'Open settings'),
      );
}
