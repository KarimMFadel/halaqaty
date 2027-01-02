import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/identity/identity_provider.dart';
import 'package:halaqaty_mobile/core/retry_key.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_discovery_controller.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_api_client.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_presence_controller.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_realtime_client.dart';

enum DirectChatStatus { idle, loading, ready, error, accessLost }

typedef DirectChatCredentials
    = Future<({String token, String sessionId, String userId})> Function();

class DirectChatControllerState {
  const DirectChatControllerState({
    this.status = DirectChatStatus.idle,
    this.messages = const [],
    this.hasMore = false,
    this.nextBefore,
    this.errorMessage,
    this.replyTarget,
  });

  final DirectChatStatus status;
  final List<ChatMessage> messages;
  final bool hasMore;
  final String? nextBefore;
  final String? errorMessage;

  /// The message the next text send replies to, if any (FR-025).
  final ChatReplyPreview? replyTarget;

  DirectChatControllerState copyWith({
    DirectChatStatus? status,
    List<ChatMessage>? messages,
    bool? hasMore,
    String? nextBefore,
    String? errorMessage,
    ChatReplyPreview? replyTarget,
    bool clearReplyTarget = false,
  }) =>
      DirectChatControllerState(
        status: status ?? this.status,
        messages: messages ?? this.messages,
        hasMore: hasMore ?? this.hasMore,
        nextBefore: nextBefore ?? this.nextBefore,
        errorMessage: errorMessage ?? this.errorMessage,
        replyTarget:
            clearReplyTarget ? null : (replyTarget ?? this.replyTarget),
      );
}

class DirectChatController extends StateNotifier<DirectChatControllerState> {
  DirectChatController(this._api, this._credentials,
      {this.presence,
      ChatRealtimePresenceClient? realtime,
      ChatRetryDelay? retryDelay})
      : _realtime = realtime,
        _retryDelay = retryDelay ?? Future<void>.delayed,
        super(const DirectChatControllerState());

  final ChatApiClient _api;
  final DirectChatCredentials _credentials;
  final ChatPresenceController? presence;
  final ChatRealtimePresenceClient? _realtime;
  final ChatRetryDelay _retryDelay;
  StreamSubscription<ChatRealtimeEvent>? _subscription;
  String? _peerId;
  final _retryKey = RetryKey(newChatIdempotencyKey);

  /// The connection came back while the first page was still loading.
  bool _catchUpOnceReady = false;

  Future<void> open(String peerId) async {
    _peerId = peerId;
    _catchUpOnceReady = false;
    state = const DirectChatControllerState(status: DirectChatStatus.loading);
    try {
      final credentials = await _credentials();
      final realtime = _realtime;
      if (realtime != null) {
        await _subscription?.cancel();
        _subscription = realtime
            .directChatEvents(peerId,
                token: credentials.token,
                backendSessionId: credentials.sessionId)
            .listen(handleRealtimeEvent);
      }
      final page = await _api.listDirectMessages(
        token: credentials.token,
        sessionId: credentials.sessionId,
        userId: peerId,
      );
      state = DirectChatControllerState(
        status: DirectChatStatus.ready,
        // A realtime event may arrive after subscription and before the REST
        // snapshot completes. Merge the snapshot so that message is not lost.
        messages: reconcileChatMessages(state.messages, page.messages),
        hasMore: page.hasMore,
        nextBefore: page.nextBefore,
      );
      if (_catchUpOnceReady) unawaited(_recoverAfterReconnect(peerId));
      await presence?.markDirectMessagesRead(page.messages, peerId);
    } catch (error) {
      state = DirectChatControllerState(
        status: _isAccessLost(error)
            ? DirectChatStatus.accessLost
            : DirectChatStatus.error,
        errorMessage: _safeError(error),
      );
    }
  }

  /// Sends an ephemeral typing command through the already authenticated DM
  /// connection. The server remains the authorization authority.
  Future<void> setTyping(bool isTyping) async {
    final peerId = _peerId;
    if (peerId == null || state.status != DirectChatStatus.ready) return;
    await _realtime?.sendTyping(dmPeerId: peerId, isTyping: isTyping);
  }

  /// Projects a shared authenticated realtime event while this DM is open.
  void handleRealtimeEvent(ChatRealtimeEvent event) {
    final peerId = _peerId;
    if (peerId == null) return;
    switch (event) {
      case final ChatMessageEvent message
          when message.message.circleId == null &&
              message.message.dmPeerId != null &&
              (message.message.dmPeerId == peerId ||
                  message.message.senderId == peerId):
        presence?.handleRealtimeEvent(event);
        state = state.copyWith(
            messages: mergeLiveChatMessage(state.messages, message.message));
        unawaited(presence?.markDirectMessagesRead([message.message], peerId));
      case ChatMessageReadEvent():
        // Kept by message ID, also when it overtakes the answer to the send.
        presence?.handleRealtimeEvent(event);
      case final ChatTypingEvent typing when typing.dmPeerId == peerId:
        presence?.handleRealtimeEvent(event);
      case final ChatMessageDeletedEvent deleted
          when state.messages.any((message) => message.id == deleted.messageId):
        final target = state.replyTarget;
        state = state.copyWith(
          messages: state.messages
              .map((message) => message.id == deleted.messageId
                  ? _redacted(message, deleted.deletedAt)
                  : message)
              .toList(growable: false),
          // Deleted content is never kept in a chosen reply target.
          replyTarget: target?.id == deleted.messageId
              ? ChatReplyPreview(
                  id: target!.id,
                  senderName: target.senderName,
                  preview: '',
                  deleted: true,
                )
              : null,
        );
      case ChatReconnectedEvent():
        if (state.status == DirectChatStatus.ready) {
          unawaited(_recoverAfterReconnect(peerId));
        } else {
          _catchUpOnceReady = true;
        }
      default:
        break;
    }
  }

  /// Catches up with what happened while the connection was away.
  Future<void> _recoverAfterReconnect(String peerId) async {
    var caughtUp = await _reconcile(peerId);
    for (final delay in chatCatchUpDelays) {
      if (caughtUp || !mounted || _peerId != peerId) break;
      await _retryDelay(delay);
      if (!mounted || _peerId != peerId) return;
      caughtUp = await _reconcile(peerId);
    }
    if (!mounted || _peerId != peerId) return;
    await presence?.markDirectMessagesRead(state.messages, peerId);
  }

  ChatMessage _redacted(ChatMessage message, DateTime deletedAt) => ChatMessage(
        id: message.id,
        senderId: message.senderId,
        circleId: message.circleId,
        dmPeerId: message.dmPeerId,
        content: '',
        type: message.type,
        sentAt: message.sentAt,
        deliveryStatus: message.deliveryStatus,
        senderName: message.senderName,
        replyToId: message.replyToId,
        replyPreview: message.replyPreview == null
            ? null
            : ChatReplyPreviewProjection(
                id: message.replyPreview!.id,
                senderName: message.replyPreview!.senderName,
                preview: '',
                deleted: true,
              ),
        deletedAt: message.deletedAt ?? deletedAt,
        readReceipts: message.readReceipts,
      );

  /// Merges the newest page into the history. False when it could not load.
  Future<bool> _reconcile(String peerId) async {
    try {
      final credentials = await _credentials();
      final page = await _api.listDirectMessages(
        token: credentials.token,
        sessionId: credentials.sessionId,
        userId: peerId,
      );
      if (!mounted || _peerId != peerId) return true;
      state = state.copyWith(
        messages: reconcileChatMessages(state.messages, page.messages),
        hasMore: page.hasMore,
        nextBefore: page.nextBefore,
      );
      return true;
    } catch (_) {
      // Best effort: the history on screen stays.
      return false;
    }
  }

  Future<void> loadOlder() async {
    final peerId = _peerId;
    if (peerId == null || !state.hasMore || state.nextBefore == null) return;
    try {
      final credentials = await _credentials();
      final page = await _api.listDirectMessages(
        token: credentials.token,
        sessionId: credentials.sessionId,
        userId: peerId,
        before: state.nextBefore,
      );
      state = state.copyWith(
        status: DirectChatStatus.ready,
        messages: mergeChatMessages(state.messages, page.messages),
        hasMore: page.hasMore,
        nextBefore: page.nextBefore,
      );
      await presence?.markDirectMessagesRead(page.messages, peerId);
    } catch (error) {
      state = state.copyWith(errorMessage: _safeError(error));
    }
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    super.dispose();
  }

  /// Chooses the message the next text send replies to.
  void selectReplyTarget(ChatReplyPreview target) {
    state = state.copyWith(replyTarget: target.redactedIfDeleted());
  }

  void clearReplyTarget() {
    state = state.copyWith(clearReplyTarget: true);
  }

  /// Sends a text message, as a reply when a reply target is chosen. The
  /// target is cleared only if it is still the one that was sent. Pressing send
  /// again after a failure repeats the same message, so it is never sent twice.
  Future<bool> sendText(String content) async {
    final peerId = _peerId;
    if (peerId == null || state.status != DirectChatStatus.ready) return false;
    if (validateChatText(content) != ChatTextValidation.valid) return false;
    final reply = state.replyTarget;
    try {
      final credentials = await _credentials();
      final idempotencyKey = _retryKey.forContent([peerId, reply?.id, content]);
      final message = reply == null
          ? await _api.sendDirectTextMessage(
              token: credentials.token,
              sessionId: credentials.sessionId,
              userId: peerId,
              content: content,
              idempotencyKey: idempotencyKey,
            )
          : await _api.sendDirectReplyMessage(
              token: credentials.token,
              sessionId: credentials.sessionId,
              userId: peerId,
              content: content,
              replyToId: reply.id,
              idempotencyKey: idempotencyKey,
            );
      _retryKey.answered();
      state = state.copyWith(
        messages: mergeChatMessages(state.messages, [message]),
        clearReplyTarget: identical(state.replyTarget, reply),
      );
      return true;
    } catch (error) {
      if (_isAccessLost(error)) {
        state = DirectChatControllerState(
          status: DirectChatStatus.accessLost,
          errorMessage: _safeError(error),
        );
      } else {
        state = state.copyWith(errorMessage: _safeError(error));
      }
      return false;
    }
  }

  /// An emptied draft ends the failed send: the same words written later are a
  /// new message.
  void draftEmptied() => _retryKey.answered();

  static bool _isAccessLost(Object error) =>
      error is ChatApiException &&
      (error.statusCode == 401 ||
          error.statusCode == 403 ||
          error.statusCode == 404);

  static String _safeError(Object error) {
    if (error is ChatApiException &&
        (error.statusCode == 401 ||
            error.statusCode == 403 ||
            error.statusCode == 404)) {
      return 'This conversation is unavailable';
    }
    return 'Chat request failed.';
  }
}

final directChatControllerProvider = StateNotifierProvider.autoDispose
    .family<DirectChatController, DirectChatControllerState, String>(
        (ref, peerId) {
  final auth = ref.watch(authControllerProvider);
  Future<({String token, String sessionId, String userId})>
      credentials() async {
    final sessionId = auth.sessionId;
    final token = await ref.read(identityProvider).token();
    final userId = auth.user?.id;
    if (token == null ||
        token.isEmpty ||
        sessionId == null ||
        sessionId.isEmpty ||
        userId == null) {
      throw StateError('User not authenticated');
    }
    return (token: token, sessionId: sessionId, userId: userId);
  }

  final presence = ChatPresenceController(
    ref.watch(chatApiClientProvider),
    credentials,
    marked: ref.watch(markedMessagesProvider),
  );
  ref.onDispose(presence.dispose);
  return DirectChatController(ref.watch(chatApiClientProvider), credentials,
      presence: presence,
      realtime:
          ref.watch(chatRealtimeClientProvider) as ChatRealtimePresenceClient);
});
