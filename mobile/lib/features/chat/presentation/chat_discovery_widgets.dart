import 'package:flutter/material.dart';

import 'package:halaqaty_mobile/core/deleted_user.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_discovery_controller.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_protocol_constants.dart';
import 'package:halaqaty_mobile/features/chat/domain/chat_models.dart';
import 'package:halaqaty_mobile/features/chat/presentation/chat_ui_labels.dart';

/// The message being replied to, above the composer, with a button that
/// cancels the reply. Direct and group chat share it.
class ChatReplyTargetBar extends StatelessWidget {
  const ChatReplyTargetBar(
      {required this.reply, required this.onCancel, super.key});

  final ChatReplyPreview reply;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Row(
      children: [
        Expanded(child: ChatReplyPreviewView(reply: reply)),
        IconButton(
          tooltip: rtl ? 'إلغاء الرد' : 'Cancel reply',
          icon: const Icon(Icons.close),
          onPressed: onCancel,
        ),
      ],
    );
  }
}

/// Safe quoted reply preview. Deleted targets intentionally expose no text.
class ChatReplyPreviewView extends StatelessWidget {
  const ChatReplyPreviewView({required this.reply, super.key});

  final ChatReplyPreview reply;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    // An erased person whose name was not kept has no name (FR-056).
    final sender = reply.senderName.isNotEmpty
        ? localizedPersonName(reply.senderName, rtl: rtl)
        : (rtl ? ChatUiLabels.memberFallback : ChatUiLabels.memberFallbackEn);
    final label = rtl ? 'الرد على $sender' : 'Reply to $sender';
    final quote = reply.deleted
        ? (rtl ? 'الرسالة الأصلية محذوفة' : 'Original message deleted')
        : reply.preview;
    return Semantics(
      container: true,
      label: label,
      value: quote,
      excludeSemantics: true,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              const Icon(Icons.reply, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(sender, maxLines: 1, overflow: TextOverflow.ellipsis),
                    Text(
                      quote,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ChatReplyComposer extends StatefulWidget {
  const ChatReplyComposer({
    required this.reply,
    required this.onSend,
    this.onCancel,
    super.key,
  });

  final ChatReplyPreview? reply;
  final ValueChanged<String> onSend;
  final VoidCallback? onCancel;

  @override
  State<ChatReplyComposer> createState() => _ChatReplyComposerState();
}

class _ChatReplyComposerState extends State<ChatReplyComposer> {
  final _textController = TextEditingController();

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reply = widget.reply;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (reply != null) ChatReplyPreviewView(reply: reply),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _textController,
                textDirection: Directionality.of(context),
                decoration: InputDecoration(
                  hintText: Directionality.of(context) == TextDirection.rtl
                      ? 'اكتب ردًا'
                      : 'Write a reply',
                ),
                maxLength: ChatLimits.maxContentLength,
              ),
            ),
            IconButton(
              tooltip: Directionality.of(context) == TextDirection.rtl
                  ? 'إرسال'
                  : 'Send',
              icon: const Icon(Icons.send),
              onPressed: () {
                final text = _textController.text.trim();
                if (validateChatText(text) != ChatTextValidation.valid) return;
                widget.onSend(text);
                _textController.clear();
              },
            ),
            if (widget.onCancel != null)
              IconButton(
                tooltip: Directionality.of(context) == TextDirection.rtl
                    ? 'إلغاء الرد'
                    : 'Cancel reply',
                icon: const Icon(Icons.close),
                onPressed: widget.onCancel,
              ),
          ],
        ),
      ],
    );
  }
}

class ChatSearchResults extends StatelessWidget {
  const ChatSearchResults({required this.messages, super.key});

  final List<ChatMessage> messages;

  @override
  Widget build(BuildContext context) => ListView(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        children: [
          for (final message in messages)
            Card(
              child: ListTile(
                key: ValueKey(message.id),
                title: Text(message.content),
                subtitle: message.senderName == null
                    ? null
                    : Text(localizedPersonName(message.senderName!,
                        rtl: Directionality.of(context) == TextDirection.rtl)),
              ),
            ),
        ],
      );
}

class ChatPinnedBar extends StatelessWidget {
  const ChatPinnedBar({required this.messages, super.key});

  final List<ChatMessage> messages;

  @override
  Widget build(BuildContext context) => ListView(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        children: [
          for (final message in messages)
            Card(
              child: ListTile(
                key: ValueKey('pinned-${message.id}'),
                leading: const Icon(Icons.push_pin),
                title: Text(message.content),
              ),
            ),
        ],
      );
}

class ChatPinLimitNotice extends StatelessWidget {
  const ChatPinLimitNotice({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Directionality.of(context) == TextDirection.rtl
        ? 'تم تثبيت خمس رسائل بالفعل'
        : 'Five messages are already pinned';
    return Semantics(
      container: true,
      liveRegion: true,
      label: text,
      excludeSemantics: true,
      child: Row(
        children: [
          const Icon(Icons.info_outline),
          const SizedBox(width: 8),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}

class ChatDiscoveryErrorView extends StatelessWidget {
  const ChatDiscoveryErrorView(
      {required this.failure, this.onDismiss, super.key});

  final ChatDiscoveryFailure? failure;

  /// Shows a close button that puts the failure away, when given.
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final text = switch (failure) {
      ChatDiscoveryFailure.unauthorized =>
        rtl ? 'لا يمكنك الوصول إلى هذه المحادثة' : 'Chat access is unavailable',
      ChatDiscoveryFailure.conflict => rtl
          ? 'تعارضت العملية مع حالة المحادثة الحالية'
          : 'Chat action conflicts with current state',
      ChatDiscoveryFailure.unavailable => rtl
          ? 'خدمة المحادثة غير متاحة مؤقتًا'
          : 'Chat service is temporarily unavailable',
      _ => rtl ? 'تعذر تنفيذ طلب المحادثة' : 'Chat request failed',
    };
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      liveRegion: true,
      label: text,
      // Compact, so at large text it leaves the thread its room.
      child: Card(
        color: scheme.errorContainer,
        child: Padding(
          padding: EdgeInsetsDirectional.only(
              start: 12, end: onDismiss == null ? 12 : 0, top: 4, bottom: 4),
          child: Row(
            children: [
              ExcludeSemantics(
                child:
                    Icon(Icons.error_outline, color: scheme.onErrorContainer),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ExcludeSemantics(
                  child: Text(text,
                      style: TextStyle(color: scheme.onErrorContainer)),
                ),
              ),
              if (onDismiss case final dismiss?)
                IconButton(
                  tooltip: rtl ? ChatUiLabels.dismiss : ChatUiLabels.dismissEn,
                  color: scheme.onErrorContainer,
                  onPressed: dismiss,
                  icon: const Icon(Icons.close),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
