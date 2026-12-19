import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

/// Shows a manager's request to speak over [child] (XF-006).
///
/// The room places it at the bottom to keep the microphone button in view;
/// chat places it at the top to keep the composer in view.
class SpeakRequestHost extends ConsumerStatefulWidget {
  const SpeakRequestHost({
    super.key,
    required this.sessionId,
    required this.child,
    this.isOverChat = false,
  });

  final String sessionId;
  final Widget child;

  /// Opening from chat returns to the room first, so the button is visible.
  final bool isOverChat;

  @override
  ConsumerState<SpeakRequestHost> createState() => _SpeakRequestHostState();
}

class _SpeakRequestHostState extends ConsumerState<SpeakRequestHost> {
  /// The request that arrived while this host was visible. Only that host
  /// announces it, so moving between room and chat does not repeat it.
  String? _announcedEventId;

  @override
  Widget build(BuildContext context) {
    final provider = sessionRoomControllerProvider(widget.sessionId);
    final isVisible = TickerMode.valuesOf(context).enabled;
    ref.listen(provider.select((state) => state.speakRequest), (_, request) {
      if (request != null && isVisible) _announcedEventId = request.eventId;
    });
    final request = ref.watch(provider.select((state) => state.speakRequest));
    final isMicrophoneOn =
        ref.watch(provider.select((state) => state.isMicrophoneOn));
    final controller = ref.read(provider.notifier);
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (request != null)
          SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                  12, widget.isOverChat ? kToolbarHeight + 8 : 8, 12, 8),
              child: Align(
                alignment: widget.isOverChat
                    ? Alignment.topCenter
                    : Alignment.bottomCenter,
                child: _SpeakRequestBanner(
                  key: ValueKey(request.eventId),
                  role: request.requestedByRole,
                  isMicrophoneOn: isMicrophoneOn,
                  isAnnounced: _announcedEventId == request.eventId,
                  onDismiss: controller.dismissSpeakRequest,
                  onOpenMicrophone: () {
                    if (widget.isOverChat) Navigator.of(context).pop();
                    controller.dismissSpeakRequest();
                    unawaited(controller.openMicrophone());
                  },
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _SpeakRequestBanner extends StatelessWidget {
  const _SpeakRequestBanner({
    super.key,
    required this.role,
    required this.isMicrophoneOn,
    required this.isAnnounced,
    required this.onDismiss,
    required this.onOpenMicrophone,
  });

  final CircleRole role;
  final bool isMicrophoneOn;
  final bool isAnnounced;
  final VoidCallback onDismiss;
  final VoidCallback onOpenMicrophone;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    const minimumSize = Size(48, 48);
    return Material(
      key: const Key('speakRequestBanner'),
      elevation: 6,
      color: scheme.primaryContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.primary),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 480,
          // Leaves the room's microphone button in view with large text.
          maxHeight: MediaQuery.sizeOf(context).height / 3,
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          // Text and buttons scroll apart, so long text cannot push the buttons
          // out of sight.
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                flex: 2,
                child: SingleChildScrollView(
                  child: Row(
                    children: [
                      _SoftPulse(
                        child: CircleAvatar(
                          backgroundColor: scheme.primary,
                          foregroundColor: scheme.onPrimary,
                          child: const Icon(Icons.record_voice_over),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Semantics(
                          container: true,
                          liveRegion: isAnnounced,
                          child: Text(
                            SessionUiLabels.speakRequest(role, rtl,
                                isMicrophoneOn: isMicrophoneOn),
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(color: scheme.onPrimaryContainer),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Flexible(
                flex: 3,
                child: SingleChildScrollView(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.end,
                    children: [
                      if (!isMicrophoneOn)
                        FilledButton.icon(
                          key: const Key('speakRequestOpenMicrophone'),
                          style:
                              FilledButton.styleFrom(minimumSize: minimumSize),
                          onPressed: onOpenMicrophone,
                          icon: const Icon(Icons.mic),
                          label: Text(SessionUiLabels.microphoneAction(
                              isOn: false, rtl: rtl)),
                        ),
                      TextButton(
                        key: const Key('speakRequestDismiss'),
                        style: TextButton.styleFrom(
                          minimumSize: minimumSize,
                          foregroundColor: scheme.onPrimaryContainer,
                        ),
                        onPressed: onDismiss,
                        child: Text(isMicrophoneOn
                            ? (rtl ? SessionUiLabels.acknowledge : 'OK')
                            : (rtl ? SessionUiLabels.notNow : 'Not now')),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A slow, small scale change that stays still when motion is reduced.
class _SoftPulse extends StatefulWidget {
  const _SoftPulse({required this.child});

  final Widget child;

  @override
  State<_SoftPulse> createState() => _SoftPulseState();
}

class _SoftPulseState extends State<_SoftPulse>
    with SingleTickerProviderStateMixin {
  late final _animation = AnimationController(
    vsync: this,
    lowerBound: 0.9,
    value: 1,
    duration: const Duration(milliseconds: 1200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    if (reduceMotion) {
      _animation.value = 1;
    } else if (!_animation.isAnimating) {
      _animation.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ScaleTransition(scale: _animation, child: widget.child);
}
