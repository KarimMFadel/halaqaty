import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/core/deleted_user.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_discovery_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_moderation_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_presence_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_safety_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/group_chat_controller.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_realtime_client.dart';
import 'package:halaqaty_mobile/features/chat/domain/chat_models.dart';
import 'package:halaqaty_mobile/features/chat/presentation/chat_discovery_widgets.dart';
import 'package:halaqaty_mobile/features/chat/presentation/chat_media_widgets.dart';
import 'package:halaqaty_mobile/features/chat/presentation/chat_safety_widgets.dart';
import 'package:halaqaty_mobile/features/chat/presentation/chat_status_widgets.dart';
import 'package:halaqaty_mobile/features/chat/presentation/chat_ui_labels.dart';
import 'package:halaqaty_mobile/features/chat/presentation/chat_widgets.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';

/// The group thread without its page: messages, typing, pins and composer.
/// The chat page puts it under its own bar; the live room shows it as one of
/// its views (F-020), where the room owns the chat's lifecycle.
class GroupChatBody extends ConsumerStatefulWidget {
  const GroupChatBody({
    super.key,
    required this.circleId,
    required this.onExit,
    this.readOnly = false,
    this.ownsChat = true,
    this.attachWhileTyping = true,
  });

  final String circleId;
  final bool readOnly;

  /// Leaves the chat when access is lost; the parent decides where to.
  final VoidCallback onExit;

  /// Whether this body opens the chat and closes it when it goes. The room
  /// keeps the chat open across its views, so it passes false.
  final bool ownsChat;

  /// Whether the attach bar stays while the keyboard is open. The room has
  /// its own bar below, so it hides attaching while typing to keep room for
  /// the messages.
  final bool attachWhileTyping;

  @override
  ConsumerState<GroupChatBody> createState() => _GroupChatBodyState();
}

class _GroupChatBodyState extends ConsumerState<GroupChatBody> {
  late final GroupChatController _controller;
  late final ChatDiscoveryController _discovery;
  final _messagesScrollController = ScrollController();
  void Function()? _removePresenceListener;

  @override
  void initState() {
    super.initState();
    _controller =
        ref.read(groupChatControllerProvider(widget.circleId).notifier);
    _discovery =
        ref.read(chatDiscoveryControllerProvider(widget.circleId).notifier);
    _removePresenceListener =
        _controller.presence?.addListener(_onPresenceChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_discovery.loadPinned(widget.circleId));
      if (!ref.read(chatSafetyControllerProvider).loaded) {
        unawaited(ref.read(chatSafetyControllerProvider.notifier).load());
      }
    });
    if (!widget.ownsChat) return;
    // Riverpod forbids provider writes during mount; defer the projection
    // flag until the first frame while opening the authoritative history.
    Future<void>.microtask(() {
      if (mounted) _controller.setReadOnly(widget.readOnly);
    });
    unawaited(_controller.open(widget.circleId));
  }

  @override
  void dispose() {
    _removePresenceListener?.call();
    _messagesScrollController.dispose();
    if (widget.ownsChat) unawaited(_controller.close());
    super.dispose();
  }

  void _onPresenceChanged(ChatPresenceState _) {
    if (mounted) setState(() {});
  }

  /// A long press on one's own message chooses it as the reply target; on
  /// someone else's it opens a small menu: reply, report the message, report
  /// the person, or block them (OQ-072).
  Future<void> _onLongPress(BuildContext anchor, ChatMessage message,
      {required bool own, required String senderName}) async {
    void reply() => _discovery.selectReplyTarget(ChatReplyPreview(
          id: message.id,
          senderName: senderName,
          preview: message.content,
          deleted: message.deletedAt != null,
        ));
    if (own) {
      reply();
      return;
    }
    final readOnly =
        ref.read(groupChatControllerProvider(widget.circleId)).readOnly;
    final action = await showChatMessageActions(anchor,
        personName: senderName, canReply: !readOnly);
    if (action == null || !mounted) return;
    if (action == ChatMessageAction.reply) {
      reply();
      return;
    }
    final blocked = await runChatSafetyAction(context, ref, action,
        personId: message.senderId,
        personName: senderName,
        messageId: message.id);
    if (blocked && action == ChatMessageAction.block && mounted) {
      // Reload so replies quoting the blocked person drop the quote too.
      unawaited(_controller.open(widget.circleId));
      unawaited(_discovery.loadPinned(widget.circleId));
    }
  }

  /// Reads the pinned list again when the history shows that someone else
  /// pinned or unpinned a message, or that a pinned one was deleted.
  void _followPins(List<ChatMessage>? before, List<ChatMessage> after) {
    final known = {
      for (final message in before ?? const <ChatMessage>[]) message.id: message
    };
    final pins = ref.read(chatDiscoveryControllerProvider(widget.circleId));
    final isStale = after.any((message) {
      final old = known[message.id];
      if (old == null) return false;
      return (old.pinnedAt == null) != (message.pinnedAt == null) ||
          (old.deletedAt == null &&
              message.deletedAt != null &&
              pins.isPinned(message));
    });
    if (isStale) unawaited(_discovery.refreshPins(widget.circleId));
  }

  /// Opens the edit sheet for one terminally failed draft (FR-008): the
  /// controller rotates the idempotency key, so the edited text is a fresh
  /// logical send rather than a key-conflicting replay.
  Future<void> _editTerminalDraft(
      BuildContext context, ChatMessage message) async {
    final controller = TextEditingController(text: message.content);
    final edited = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
            GroupChatLabels(Directionality.of(context) == TextDirection.rtl)
                .editDraft),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: null,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(
                GroupChatLabels(Directionality.of(context) == TextDirection.rtl)
                    .cancelEdit),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: Text(
                GroupChatLabels(Directionality.of(context) == TextDirection.rtl)
                    .saveEdit),
          ),
        ],
      ),
    );
    controller.dispose();
    if (edited != null && mounted) {
      await _controller.editPending(message.id, edited);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(groupChatControllerProvider(widget.circleId));
    ref.listen(
        groupChatControllerProvider(widget.circleId)
            .select((state) => state.messages),
        _followPins);
    final discovery =
        ref.watch(chatDiscoveryControllerProvider(widget.circleId));
    final currentUserId = ref.watch(authControllerProvider).user?.id;
    final members =
        ref.watch(circleMembersProvider(widget.circleId)).valueOrNull;
    final myRole = members
        ?.where((member) => member.userId == currentUserId)
        .firstOrNull
        ?.role;
    final isTeacher = myRole == CircleRole.teacher;
    // Students may not pin (ROLES.md); an unknown role is offered nothing.
    final canPin = !state.readOnly && (myRole?.isStaff ?? false);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final memberNames = {
      for (final member in members ?? const <CircleMember>[])
        member.userId: localizedPersonName(member.displayName, rtl: rtl),
    };
    final moderation = ref.read(chatModerationControllerProvider.notifier);
    // The server already leaves out a blocked person's messages; this drops
    // the ones loaded or delivered before the block.
    final safety = ref.watch(chatSafetyControllerProvider);
    final visibleMessages = safety.blocked.isEmpty
        ? state.messages
        : [
            for (final message in state.messages)
              if (!safety.isBlocked(message.senderId)) message
          ];
    final labels = GroupChatLabels(rtl);

    final presence = _controller.presence;
    return switch (state.status) {
      GroupChatStatus.idle || GroupChatStatus.loading => const HalaqatyLoading(
          words: (ar: ChatUiLabels.loading, en: ChatUiLabels.loadingEn)),
      GroupChatStatus.error => _ErrorStatus(
          labels: labels,
          onRetry: () => unawaited(_controller.open(widget.circleId)),
        ),
      // FR-009: lost access is terminal — say retry is unavailable and
      // offer a safe exit instead of a retry that loops without effect.
      GroupChatStatus.accessLost =>
        _AccessLostStatus(labels: labels, onExit: widget.onExit),
      GroupChatStatus.ready => Padding(
          padding: const EdgeInsets.all(8),
          child: LayoutBuilder(
            builder: (context, constraints) => Column(
              children: [
                // Notices above the thread take at most a share of the height
                // and scroll, so at large text with the keyboard open the
                // messages keep their room.
                ConstrainedBox(
                  constraints: BoxConstraints(
                      maxHeight: isChatLargeText(context)
                          ? constraints.maxHeight * _noticesShare
                          : double.infinity),
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        if (discovery.failure != null)
                          ChatDiscoveryErrorView(
                            failure: discovery.failure,
                            onDismiss: _discovery.dismissFailure,
                          ),
                        if (discovery.pinnedMessages.isNotEmpty)
                          ChatPinnedBar(messages: discovery.pinnedMessages),
                        if (discovery.pinLimitReached)
                          const ChatPinLimitNotice(),
                        if (presence != null)
                          ChatTypingIndicator(
                            count: presence
                                .typingUserIdsFor(circleId: widget.circleId)
                                .length,
                          ),
                        if (state.actionErrorMessage != null)
                          _ActionErrorLabel(labels: labels),
                        if (state.hasMore)
                          ChatLoadOlderButton(onPressed: _controller.loadOlder),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  // Controller state is newest-first; the thread displays it
                  // reversed once per build so the newest message sits above
                  // the composer.
                  child: visibleMessages.isEmpty
                      ? Center(child: Text(labels.empty))
                      : ListView.builder(
                          controller: _messagesScrollController,
                          reverse: true,
                          itemCount: visibleMessages.length,
                          itemBuilder: (context, index) {
                            // A live message from someone with no message in
                            // the loaded page takes their member name.
                            final shown = visibleMessages[index];
                            final message = shown.senderName == null &&
                                    memberNames[shown.senderId] != null
                                ? shown.withSenderName(
                                    memberNames[shown.senderId]!)
                                : shown;
                            final terminalError =
                                state.terminalFailures[message.id];
                            final isPinned = discovery.isPinned(message);
                            return Column(
                              children: [
                                Builder(
                                  builder: (anchor) => GestureDetector(
                                    onLongPress: () => unawaited(_onLongPress(
                                      anchor,
                                      message,
                                      own: message.senderId == currentUserId,
                                      senderName: message.senderName == null
                                          ? labels.memberFallback
                                          : localizedPersonName(
                                              message.senderName!,
                                              rtl: rtl),
                                    )),
                                    child: ChatMessageBubble(
                                      message: message,
                                      isOwn: message.senderId == currentUserId,
                                      readers: message.senderId == currentUserId
                                          ? _readers(
                                              message, memberNames, labels)
                                          : const [],
                                      hasTerminalFailure: terminalError != null,
                                      // A read-only (archived) conversation must
                                      // not offer any mutation affordance.
                                      canDelete: !state.readOnly &&
                                          moderation.canDelete(message,
                                              userId: currentUserId ?? '',
                                              isTeacher: isTeacher,
                                              now: DateTime.now().toUtc()),
                                      isPinned: isPinned,
                                      onTogglePin:
                                          !canPin || message.deletedAt != null
                                              ? null
                                              : () => unawaited(
                                                    isPinned
                                                        ? _discovery.unpin(
                                                            widget.circleId,
                                                            message.id)
                                                        : _discovery.pin(
                                                            widget.circleId,
                                                            message.id),
                                                  ),
                                      onDelete: () => unawaited(_deleteMessage(
                                          moderation, message, isTeacher)),
                                    ),
                                  ),
                                ),
                                if (terminalError != null)
                                  _TerminalFailureActions(
                                    labels: labels,
                                    message: message,
                                    onEdit: () =>
                                        _editTerminalDraft(context, message),
                                    onDiscard: () => unawaited(
                                        _controller.discardPending(message.id)),
                                    onRetry: () => unawaited(
                                        _controller.retryPending(
                                            idempotencyKey: message.id)),
                                  ),
                              ],
                            );
                          },
                        ),
                ),
                if (!state.readOnly) ...[
                  if (widget.attachWhileTyping ||
                      MediaQuery.viewInsetsOf(context).bottom == 0)
                    ChatMediaComposerBar(circleId: widget.circleId),
                  if (discovery.replyTarget case final reply?)
                    ChatReplyTargetBar(
                      reply: reply,
                      onCancel: _discovery.clearReplyTarget,
                    ),
                  ChatComposer(
                    onSend: (content) async {
                      final submittedReply = discovery.replyTarget;
                      final accepted = await _controller.sendText(
                        content,
                        replyToId: submittedReply?.id,
                      );
                      if (accepted) {
                        if (mounted &&
                            ref
                                    .read(chatDiscoveryControllerProvider(
                                        widget.circleId))
                                    .replyTarget ==
                                submittedReply) {
                          _discovery.clearReplyTarget();
                        }
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted && _messagesScrollController.hasClients) {
                            unawaited(_messagesScrollController.animateTo(
                              0,
                              duration: const Duration(milliseconds: 200),
                              curve: Curves.easeOut,
                            ));
                          }
                        });
                      }
                      return accepted;
                    },
                    onTyping: _controller.setTyping,
                  ),
                ] else
                  Semantics(
                    container: true,
                    label: labels.readOnly,
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(labels.readOnly),
                    ),
                  ),
              ],
            ),
          ),
        ),
    };
  }

  /// Who read an own message, named from the circle's members. A reader no
  /// longer in the circle, or erased, is a Member (FR-014, FR-056).
  List<ChatReader> _readers(ChatMessage message,
      Map<String, String> memberNames, GroupChatLabels labels) {
    final receipts =
        _controller.presence?.readReceiptsFor(message) ?? message.readReceipts;
    return [
      for (final receipt in receipts)
        ChatReader(
          name: memberNames[receipt.readerId] ?? labels.memberFallback,
          readAt: receipt.readAt,
        ),
    ];
  }

  Future<void> _deleteMessage(ChatModerationController moderation,
      ChatMessage message, bool isTeacher) async {
    final deletedAt = DateTime.now().toUtc();
    final deleted = await moderation.deleteCircleMessage(
        widget.circleId, message,
        now: deletedAt, isTeacher: isTeacher);
    if (deleted && mounted) {
      _controller.handleRealtimeEvent(ChatMessageDeletedEvent(
        eventId: 'local-delete-${message.id}',
        messageId: message.id,
        deletedAt: deletedAt,
      ));
    }
  }
}

/// The most of the thread's height the notices above it may take at large
/// text.
const _noticesShare = 0.2;

class _ErrorStatus extends StatelessWidget {
  const _ErrorStatus({required this.labels, required this.onRetry});

  final GroupChatLabels labels;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Never the raw controller error: safe localized copy only.
            Text(
              labels.historyError,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: Theme.of(context).colorScheme.error),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              child: OutlinedButton(
                onPressed: onRetry,
                child: Text(labels.retry),
              ),
            ),
          ],
        ),
      );
}

/// FR-009 terminal access loss: honest copy with a safe exit, no retry loop.
class _AccessLostStatus extends StatelessWidget {
  const _AccessLostStatus({required this.labels, required this.onExit});

  final GroupChatLabels labels;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              labels.accessLost,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: Theme.of(context).colorScheme.error),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              child: OutlinedButton(
                onPressed: onExit,
                child: Text(labels.back),
              ),
            ),
          ],
        ),
      );
}

class _ActionErrorLabel extends StatelessWidget {
  const _ActionErrorLabel({required this.labels});

  final GroupChatLabels labels;

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        liveRegion: true,
        label: labels.actionFailed,
        child: ExcludeSemantics(
          child: Text(
            labels.actionFailed,
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(color: Theme.of(context).colorScheme.error),
          ),
        ),
      );
}

/// FR-008 terminal-failure affordance for one failed draft: non-color-only
/// failure semantics plus labeled 48dp edit/discard/retry controls.
class _TerminalFailureActions extends StatelessWidget {
  const _TerminalFailureActions({
    required this.labels,
    required this.message,
    required this.onEdit,
    required this.onDiscard,
    required this.onRetry,
  });

  final GroupChatLabels labels;
  final ChatMessage message;
  final VoidCallback onEdit;
  final VoidCallback onDiscard;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              container: true,
              liveRegion: true,
              label: labels.sendFailed,
              child: ExcludeSemantics(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.error_outline,
                        size: 16, color: colorScheme.error),
                    const SizedBox(width: 4),
                    Text(
                      labels.sendFailed,
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: colorScheme.error),
                    ),
                  ],
                ),
              ),
            ),
            Wrap(
              children: [
                _terminalAction(labels.editDraft, onEdit),
                _terminalAction(labels.discardDraft, onDiscard),
                _terminalAction(labels.retry, onRetry),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _terminalAction(String label, VoidCallback onPressed) =>
      ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: TextButton(
          onPressed: onPressed,
          child: Text(label),
        ),
      );
}

class GroupChatLabels {
  /// Labels of the group thread in the reading direction.
  const GroupChatLabels(this.rtl);

  final bool rtl;

  String get title => rtl ? ChatUiLabels.title : ChatUiLabels.titleEn;
  String get loading => rtl ? ChatUiLabels.loading : ChatUiLabels.loadingEn;
  String get empty => rtl ? ChatUiLabels.empty : ChatUiLabels.emptyEn;
  String get historyError =>
      rtl ? ChatUiLabels.historyError : ChatUiLabels.historyErrorEn;
  String get retry => rtl ? ChatUiLabels.retry : ChatUiLabels.retryEn;
  String get actionFailed =>
      rtl ? ChatUiLabels.actionFailed : ChatUiLabels.actionFailedEn;
  String get sendFailed =>
      rtl ? ChatUiLabels.sendFailed : ChatUiLabels.sendFailedEn;
  String get editDraft =>
      rtl ? ChatUiLabels.editDraft : ChatUiLabels.editDraftEn;
  String get discardDraft =>
      rtl ? ChatUiLabels.discardDraft : ChatUiLabels.discardDraftEn;
  String get cancelEdit => rtl ? ChatUiLabels.cancel : ChatUiLabels.cancelEn;
  String get saveEdit => rtl ? ChatUiLabels.send : ChatUiLabels.sendEn;
  String get readOnly =>
      rtl ? ChatUiLabels.readOnlyArchived : ChatUiLabels.readOnlyArchivedEn;
  String get accessLost =>
      rtl ? ChatUiLabels.accessLost : ChatUiLabels.accessLostEn;
  String get back => rtl ? ChatUiLabels.back : ChatUiLabels.backEn;
  String get search => rtl ? ChatUiLabels.search : ChatUiLabels.searchEn;
  String get memberFallback =>
      rtl ? ChatUiLabels.memberFallback : ChatUiLabels.memberFallbackEn;
}
