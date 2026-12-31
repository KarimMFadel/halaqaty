import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_discovery_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_presence_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/direct_chat_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_moderation_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_safety_controller.dart';
import 'package:halaqaty_mobile/core/deleted_user.dart';
import 'package:halaqaty_mobile/features/chat/presentation/chat_safety_widgets.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_realtime_client.dart';
import 'package:halaqaty_mobile/features/chat/domain/chat_models.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/chat/presentation/chat_discovery_widgets.dart';
import 'package:halaqaty_mobile/features/chat/presentation/chat_media_widgets.dart';
import 'package:halaqaty_mobile/features/chat/presentation/chat_ui_labels.dart';
import 'package:halaqaty_mobile/features/chat/presentation/chat_widgets.dart';
import 'package:halaqaty_mobile/features/chat/presentation/chat_status_widgets.dart';

class DirectChatScreen extends ConsumerWidget {
  const DirectChatScreen({super.key, required this.peerId});

  final String peerId;

  /// The conversation holds its account's controllers, so it starts again when
  /// the account becomes known after an offline start.
  @override
  Widget build(BuildContext context, WidgetRef ref) => _DirectChat(
        key: ValueKey(
            ref.watch(authControllerProvider.select((auth) => auth.user?.id))),
        peerId: peerId,
      );
}

class _DirectChat extends ConsumerStatefulWidget {
  const _DirectChat({super.key, required this.peerId});

  final String peerId;

  @override
  ConsumerState<_DirectChat> createState() => _DirectChatState();
}

class _DirectChatState extends ConsumerState<_DirectChat> {
  final _composer = TextEditingController();
  late final DirectChatController _controller;
  bool _typing = false;
  bool _sendFailed = false;
  bool _sending = false;
  int _draftRevision = 0;

  @override
  void initState() {
    super.initState();
    _controller =
        ref.read(directChatControllerProvider(widget.peerId).notifier);
    _controller.presence?.addListener(_onPresenceChanged);
    Future<void>.microtask(() => _controller.open(widget.peerId));
    Future<void>.microtask(() {
      if (mounted && !ref.read(chatSafetyControllerProvider).loaded) {
        unawaited(ref.read(chatSafetyControllerProvider.notifier).load());
      }
    });
  }

  /// The peer's name from their own messages, or a neutral fallback.
  String _peerName(DirectChatControllerState state, bool rtl) {
    for (final message in state.messages) {
      if (message.senderId == widget.peerId && message.senderName != null) {
        return localizedPersonName(message.senderName!, rtl: rtl);
      }
    }
    return rtl ? 'هذا الشخص' : 'this person';
  }

  /// A long press on one's own message chooses it as the reply target; on
  /// the peer's it opens a small menu: reply, report, or block (OQ-072).
  Future<void> _onLongPress(BuildContext anchor, ChatMessage message,
      {required bool own, required String peerName}) async {
    void reply() => _controller.selectReplyTarget(ChatReplyPreview(
          id: message.id,
          senderName: message.senderName ?? '',
          preview: message.content,
          deleted: false,
        ));
    if (own) {
      if (message.deletedAt == null) reply();
      return;
    }
    final action = await showChatMessageActions(anchor,
        personName: peerName, canReply: message.deletedAt == null);
    if (action == null || !mounted) return;
    if (action == ChatMessageAction.reply) {
      reply();
      return;
    }
    await runChatSafetyAction(context, ref, action,
        personId: widget.peerId, personName: peerName, messageId: message.id);
  }

  /// Report or block the peer from the bar. While blocked, the page itself
  /// offers the unblock.
  Widget _peerMenu(BuildContext context, String peerName, bool blocked) {
    final labels =
        ChatSafetyLabels(Directionality.of(context) == TextDirection.rtl);
    return PopupMenuButton<ChatMessageAction>(
      tooltip: labels.moreActions,
      onSelected: (action) => unawaited(runChatSafetyAction(
          context, ref, action,
          personId: widget.peerId, personName: peerName)),
      itemBuilder: (context) => [
        PopupMenuItem(
          value: ChatMessageAction.reportPerson,
          child: Text(labels.reportPerson),
        ),
        if (!blocked)
          PopupMenuItem(
            value: ChatMessageAction.block,
            child: Text(labels.block(peerName)),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(directChatControllerProvider(widget.peerId));
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final currentUserId = ref.watch(authControllerProvider).user?.id;
    final moderation = ref.read(chatModerationControllerProvider.notifier);
    final blocked =
        ref.watch(chatSafetyControllerProvider).isBlocked(widget.peerId);
    final peerName = _peerName(state, rtl);
    return Scaffold(
      appBar: AppBar(
        title: Text(rtl ? 'محادثة مباشرة' : 'Direct chat'),
        actions: [_peerMenu(context, peerName, blocked)],
      ),
      body: blocked
          ? ChatBlockedPeerView(
              peerId: widget.peerId,
              onUnblocked: () => unawaited(_controller.open(widget.peerId)),
            )
          : switch (state.status) {
              DirectChatStatus.loading => const HalaqatyLoading(words: (
                  ar: 'جارٍ تحميل المحادثة...',
                  en: 'Loading the chat...'
                )),
              // Recoverable load failure keeps an explicit retry path.
              DirectChatStatus.error => Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        rtl
                            ? ChatUiLabels.historyError
                            : ChatUiLabels.historyErrorEn,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: Theme.of(context).colorScheme.error),
                      ),
                      const SizedBox(height: 8),
                      Semantics(
                        button: true,
                        label: rtl ? ChatUiLabels.retry : ChatUiLabels.retryEn,
                        child: ConstrainedBox(
                          constraints:
                              const BoxConstraints(minWidth: 48, minHeight: 48),
                          child: OutlinedButton(
                            onPressed: () =>
                                unawaited(_controller.open(widget.peerId)),
                            child: ExcludeSemantics(
                              child: Text(rtl
                                  ? ChatUiLabels.retry
                                  : ChatUiLabels.retryEn),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              // FR-009: lost access is terminal — say retry is unavailable and
              // offer a safe exit instead of a retry that loops without effect.
              DirectChatStatus.accessLost => Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        rtl
                            ? ChatUiLabels.accessLost
                            : ChatUiLabels.accessLostEn,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: Theme.of(context).colorScheme.error),
                      ),
                      const SizedBox(height: 8),
                      Semantics(
                        button: true,
                        label: rtl ? ChatUiLabels.back : ChatUiLabels.backEn,
                        child: ConstrainedBox(
                          constraints:
                              const BoxConstraints(minWidth: 48, minHeight: 48),
                          child: OutlinedButton(
                            onPressed: () =>
                                unawaited(Navigator.maybePop(context)),
                            child: ExcludeSemantics(
                              child: Text(rtl
                                  ? ChatUiLabels.back
                                  : ChatUiLabels.backEn),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              _ => Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    children: [
                      if (_controller.presence case final presence?)
                        ChatTypingIndicator(
                          count: presence
                              .typingUserIdsFor(dmPeerId: widget.peerId)
                              .length,
                        ),
                      Expanded(
                        child: state.messages.isEmpty
                            ? Center(
                                child: Text(rtl
                                    ? ChatUiLabels.empty
                                    : ChatUiLabels.emptyEn))
                            : ListView.builder(
                                reverse: true,
                                itemCount: state.messages.length,
                                itemBuilder: (context, index) {
                                  final message = state.messages[index];
                                  // Long press chooses the reply target, as in
                                  // group chat (FR-025), or opens report and block.
                                  return Builder(
                                    builder: (anchor) => GestureDetector(
                                      onLongPress: () => unawaited(_onLongPress(
                                          anchor, message,
                                          own:
                                              message.senderId == currentUserId,
                                          peerName: peerName)),
                                      child: ChatMessageBubble(
                                        message: message,
                                        isOwn:
                                            message.senderId == currentUserId,
                                        isRead: _controller.presence
                                                ?.readReceiptsFor(message)
                                                .isNotEmpty ??
                                            false,
                                        canDelete: moderation.canDelete(message,
                                            userId: currentUserId ?? '',
                                            now: DateTime.now().toUtc()),
                                        onDelete: () => unawaited(
                                            _deleteMessage(
                                                moderation, message)),
                                      ),
                                    ),
                                  );
                                },
                              ),
                      ),
                      if (_sendFailed)
                        Semantics(
                          container: true,
                          liveRegion: true,
                          label: rtl
                              ? ChatUiLabels.actionFailed
                              : ChatUiLabels.actionFailedEn,
                          child: ExcludeSemantics(
                            child: Text(
                              rtl
                                  ? ChatUiLabels.actionFailed
                                  : ChatUiLabels.actionFailedEn,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(
                                      color:
                                          Theme.of(context).colorScheme.error),
                            ),
                          ),
                        ),
                      // Always mounted, as in group chat: hiding it while typing
                      // would drop an upload or a recorded note in progress.
                      ChatMediaComposerBar.direct(peerId: widget.peerId),
                      if (state.replyTarget case final reply?)
                        ChatReplyTargetBar(
                          reply: reply,
                          onCancel: _controller.clearReplyTarget,
                        ),
                      SafeArea(
                        child: Row(
                          children: [
                            Expanded(
                              child: Semantics(
                                container: true,
                                label: rtl
                                    ? ChatUiLabels.composerHint
                                    : ChatUiLabels.composerHintEn,
                                child: TextField(
                                  controller: _composer,
                                  // A long draft wraps, then scrolls inside a
                                  // capped height, as in group chat.
                                  minLines: 1,
                                  maxLines: chatComposerMaxLines(context),
                                  decoration: chatComposerDecoration(context),
                                  onChanged: (value) {
                                    _draftRevision++;
                                    if (value.trim().isEmpty) {
                                      _controller.draftEmptied();
                                    }
                                    final isTyping = value.isNotEmpty;
                                    if (isTyping != _typing) {
                                      _typing = isTyping;
                                      unawaited(
                                          _controller.setTyping(isTyping));
                                    }
                                  },
                                ),
                              ),
                            ),
                            // Empty drafts cannot be sent; a rejected send keeps
                            // the draft and announces the failure above (FR-038).
                            ValueListenableBuilder<TextEditingValue>(
                              valueListenable: _composer,
                              builder: (context, value, _) => IconButton(
                                tooltip: rtl ? 'إرسال' : 'Send',
                                icon: const Icon(Icons.send),
                                onPressed: _sending || value.text.trim().isEmpty
                                    ? null
                                    : () async {
                                        if (_sending) return;
                                        setState(() => _sending = true);
                                        final revision = _draftRevision;
                                        final message = _composer.text;
                                        try {
                                          final sent = await ref
                                              .read(
                                                  directChatControllerProvider(
                                                          widget.peerId)
                                                      .notifier)
                                              .sendText(message);
                                          if (!mounted) return;
                                          setState(() => _sendFailed = !sent);
                                          if (sent &&
                                              revision == _draftRevision) {
                                            _composer.clear();
                                            if (_typing) {
                                              _typing = false;
                                              unawaited(
                                                  _controller.setTyping(false));
                                            }
                                          }
                                        } finally {
                                          if (mounted) {
                                            setState(() => _sending = false);
                                          }
                                        }
                                      },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            },
    );
  }

  @override
  void dispose() {
    if (_typing) unawaited(_controller.setTyping(false));
    _composer.dispose();
    super.dispose();
  }

  void _onPresenceChanged(ChatPresenceState _) {
    if (mounted) setState(() {});
  }

  Future<void> _deleteMessage(
      ChatModerationController moderation, ChatMessage message) async {
    final deletedAt = DateTime.now().toUtc();
    final deleted = await moderation.deleteDirectMessage(widget.peerId, message,
        now: deletedAt);
    if (deleted && mounted) {
      _controller.handleRealtimeEvent(ChatMessageDeletedEvent(
        eventId: 'local-delete-${message.id}',
        messageId: message.id,
        deletedAt: deletedAt,
      ));
    }
  }
}
