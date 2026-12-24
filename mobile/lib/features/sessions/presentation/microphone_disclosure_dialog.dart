import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

/// Says who hears the live microphone and when it keeps working, before the
/// phone's own permission request (FR-076). Returns whether the person agreed.
///
/// A dialog and not a page: a page over the room closes the microphone.
Future<bool> askToUseMicrophone(BuildContext context, String sessionId) async =>
    await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (_) => MicrophoneDisclosureDialog(sessionId: sessionId),
    ) ??
    false;

class MicrophoneDisclosureDialog extends ConsumerWidget {
  const MicrophoneDisclosureDialog({super.key, required this.sessionId});

  final String sessionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Nothing is left to open once the session's sound is gone.
    ref.listen(
        sessionRoomControllerProvider(sessionId)
            .select((state) => state.isAudioLive), (_, isLive) {
      final route = ModalRoute.of(context);
      if (!isLive && route != null && route.isActive) {
        Navigator.of(context).removeRoute(route);
      }
    });
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final theme = Theme.of(context);
    return Dialog.fullscreen(
      key: const Key('microphoneDisclosure'),
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: Text(rtl ? 'الميكروفون' : 'Microphone'),
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ExcludeSemantics(
                  child: Icon(Icons.mic_none,
                      size: 56, color: theme.colorScheme.primary),
                ),
                const SizedBox(height: 12),
                Semantics(
                  header: true,
                  child: Text(
                    rtl
                        ? 'سيسمعك من في الجلسة'
                        : 'People in the session will hear you',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                const SizedBox(height: 16),
                for (final line in SessionUiLabels.microphoneDisclosure(rtl))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ExcludeSemantics(
                            child:
                                Text('•  ', style: theme.textTheme.bodyLarge)),
                        Expanded(
                            child:
                                Text(line, style: theme.textTheme.bodyLarge)),
                      ],
                    ),
                  ),
                const SizedBox(height: 16),
                FilledButton(
                  key: const Key('microphoneDisclosureAgree'),
                  style:
                      FilledButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: () => Navigator.of(context).pop(true),
                  child: Text(
                    rtl
                        ? 'أوافق وأفتح الميكروفون'
                        : 'Agree and turn on microphone',
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: 8),
                TextButton(
                  key: const Key('microphoneDisclosureNotNow'),
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: () => Navigator.of(context).pop(false),
                  child: Text(rtl ? SessionUiLabels.notNow : 'Not now'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
