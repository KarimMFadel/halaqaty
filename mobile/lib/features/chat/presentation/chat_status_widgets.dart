import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/features/chat/domain/chat_models.dart';

/// Delivery state projection that communicates through icon and text.
class ChatDeliveryStatusView extends StatelessWidget {
  const ChatDeliveryStatusView({required this.status, super.key});
  final ChatDeliveryStatus status;

  String get _label => switch (status) {
        ChatDeliveryStatus.pending => 'Pending',
        ChatDeliveryStatus.sent => 'Sent',
        ChatDeliveryStatus.delivered => 'Delivered',
        ChatDeliveryStatus.read => 'Read',
      };

  IconData get _icon => switch (status) {
        ChatDeliveryStatus.pending => Icons.schedule,
        ChatDeliveryStatus.sent => Icons.check,
        ChatDeliveryStatus.delivered => Icons.done_all,
        ChatDeliveryStatus.read => Icons.visibility,
      };

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        label: _label,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(_icon, size: 14),
          const SizedBox(width: 4),
          // Wraps in a narrow bubble or at large text instead of overflowing.
          Flexible(child: Text(_label)),
        ]),
      );
}

/// Textual typing indicator; expiry is owned by the presence controller.
class ChatTypingIndicator extends StatelessWidget {
  const ChatTypingIndicator({required this.count, super.key});

  /// How many people are typing. The server sends only their IDs, so no name
  /// is shown.
  final int count;

  @override
  Widget build(BuildContext context) {
    if (count == 0) return const SizedBox.shrink();
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Semantics(
      liveRegion: true,
      child: Text(count == 1
          ? (rtl ? 'جارٍ الكتابة…' : 'Typing…')
          : (rtl ? 'أكثر من شخص يكتب الآن…' : 'Several people are typing…')),
    );
  }
}
