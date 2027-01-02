import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/identity/identity_provider.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_api_client.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_presence_controller.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_protocol_constants.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_realtime_client.dart';
import 'package:halaqaty_mobile/features/chat/data/pending_message_store.dart';

/// Retry intervals for one logical chat send after its initial failure
/// (FR-008: at most three automatic retries per cycle with 1/2/4-second
/// backoff; a server `Retry-After` replaces the next delay up to 30s).
const chatRetryDelays = [
  Duration(seconds: 1),
  Duration(seconds: 2),
  Duration(seconds: 4),
];

enum GroupChatStatus { idle, loading, ready, error, accessLost }

/// Authoritative group-chat projection for one circle. [messages] is
/// deterministic `(sent_at, id)` descending (newest first); [nextBefore] is
/// the cursor for the next older page.
class GroupChatControllerState {
  const GroupChatControllerState({
    this.status = GroupChatStatus.idle,
    this.messages = const [],
    this.hasMore = false,
    this.nextBefore,
    this.errorMessage,
    this.actionErrorMessage,
    this.terminalFailures = const {},
    this.readOnly = false,
    this.hasUnseen = false,
  });

  final GroupChatStatus status;
  final List<ChatMessage> messages;
  final bool hasMore;
  final String? nextBefore;
  final String? errorMessage;
  final String? actionErrorMessage;
  final Map<String, String> terminalFailures;
  final bool readOnly;

  /// Someone else wrote while the chat was hidden (the room's chat sign).
  final bool hasUnseen;

  GroupChatControllerState copyWith({
    GroupChatStatus? status,
    List<ChatMessage>? messages,
    String? errorMessage,
    bool clearError = false,
    String? actionErrorMessage,
    bool clearActionError = false,
    Map<String, String>? terminalFailures,
    bool? readOnly,
    bool? hasUnseen,
  }) =>
      GroupChatControllerState(
        status: status ?? this.status,
        messages: messages ?? this.messages,
        hasMore: hasMore,
        nextBefore: nextBefore,
        errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
        actionErrorMessage: clearActionError
            ? null
            : (actionErrorMessage ?? this.actionErrorMessage),
        terminalFailures: terminalFailures ?? this.terminalFailures,
        readOnly: readOnly ?? this.readOnly,
        hasUnseen: hasUnseen ?? this.hasUnseen,
      );
}

typedef ChatCredentials
    = Future<({String token, String sessionId, String userId})> Function();

/// Owns message-ID deduplication and authoritative-history reconciliation
/// (FR-011): REST pages are the source of truth, realtime `chat.message`
/// events merge in by id, and unknown events trigger a safe history refresh.
class GroupChatController extends StateNotifier<GroupChatControllerState> {
  GroupChatController(
    this._api,
    this._credentials, {
    required ChatRealtimeClient realtime,
    PendingMessageStore? pendingStore,
    ChatRetryDelay? retryDelay,
    this.presence,
  })  : _realtime = realtime,
        _pendingStore = pendingStore,
        _retryDelay = retryDelay ?? Future<void>.delayed,
        super(const GroupChatControllerState());

  final ChatApiClient _api;
  final ChatCredentials _credentials;
  final ChatRealtimeClient _realtime;
  final PendingMessageStore? _pendingStore;
  final ChatRetryDelay _retryDelay;
  final ChatPresenceController? presence;

  /// The running retries, by lifecycle and message key. A retry stops when its
  /// lifecycle ends, so it must not hold back the one of a reopened chat.
  final Set<(int, String)> _activeRetries = {};
  StreamSubscription<ChatRealtimeEvent>? _subscription;
  String? _circleId;
  int _lifecycleEpoch = 0;
  int _refreshGeneration = 0;
  bool _readOnly = false;
  bool _visible = true;
  String? _userId;

  final _pinsOutdated = StreamController<void>.broadcast();

  /// Tells that the circle's pins may have changed: the history was read again
  /// after a gap, or a message was deleted. Pins have no live event of their
  /// own.
  Stream<void> get pinsOutdated => _pinsOutdated.stream;

  /// Messages loaded while the chat was hidden, read once it shows.
  final List<ChatMessage> _unread = [];

  /// Switches the projection to retained-history mode after circle archival.
  void setReadOnly(bool value) {
    _readOnly = value;
    if (!mounted) return;
    state = state.copyWith(readOnly: value);
  }

  /// Tells whether the person can see the messages. A page always can; the
  /// live room shows its chat only as one view, so it hides it in between.
  /// Messages count as read only while visible.
  /// Shows or hides the chat. Showing it reads what it held back, unless
  /// [readHeld] is false: a room that closes without showing its chat drops
  /// them unread (F-020 FR-012).
  void setVisible(bool visible, {bool readHeld = true}) {
    if (_visible == visible) return;
    _visible = visible;
    if (!visible || !mounted) return;
    final circleId = _circleId;
    if (circleId != null && readHeld) {
      unawaited(presence?.markGroupMessagesRead([..._unread], circleId));
    }
    _unread.clear();
    if (state.hasUnseen) state = state.copyWith(hasUnseen: false);
  }

  Future<void> _markRead(List<ChatMessage> messages, String circleId) async {
    // The server takes no marks in an archived circle.
    if (_readOnly) return;
    if (_visible) {
      await presence?.markGroupMessagesRead(messages, circleId);
    } else {
      _unread.addAll(messages);
    }
  }

  /// Loads the authoritative newest-first page and subscribes to the circle
  /// topic. Re-opening resets any previous projection.
  Future<void> open(String circleId) async {
    final lifecycleEpoch = ++_lifecycleEpoch;
    await _subscription?.cancel();
    _subscription = null;
    _circleId = circleId;
    _refreshGeneration++;
    _unread.clear();
    state = GroupChatControllerState(
      status: GroupChatStatus.loading,
      readOnly: _readOnly,
    );
    try {
      final credentials = await _credentials();
      if (!_isCurrentLifecycle(circleId, lifecycleEpoch)) return;
      _userId = credentials.userId;
      _subscription = _realtime
          .circleChatEvents(
            circleId,
            token: credentials.token,
            backendSessionId: credentials.sessionId,
          )
          .listen(handleRealtimeEvent);
      // Subscribe before taking the REST snapshot so commits during the
      // snapshot are either delivered live or reconciled by the page.
      await _loadInitialPage(lifecycleEpoch);
      if (!_isCurrentLifecycle(circleId, lifecycleEpoch) ||
          state.status == GroupChatStatus.accessLost) {
        return;
      }
      unawaited(_markRead(state.messages, circleId));
      await _restorePending(circleId, credentials.userId);
      if (!_isCurrentLifecycle(circleId, lifecycleEpoch) ||
          state.status == GroupChatStatus.accessLost) {
        return;
      }
      unawaited(retryPending());
    } catch (error) {
      if (!_isCurrentLifecycle(circleId, lifecycleEpoch)) return;
      // History stays usable without realtime; the next open() retries.
      // Consume a second credential check so a transient ticket failure does
      // not leave an in-flight open with an unbalanced auth attempt.
      try {
        await _credentials();
      } catch (_) {}
      if (!_isCurrentLifecycle(circleId, lifecycleEpoch)) return;
      state = state.copyWith(
        status: GroupChatStatus.error,
        errorMessage: error.toString(),
      );
    }
  }

  /// Leaves the circle chat: stops realtime updates and clears projection.
  Future<void> close() async {
    _circleId = null;
    _unread.clear();
    _lifecycleEpoch++;
    _refreshGeneration++;
    await _subscription?.cancel();
    if (!mounted) return;
    _subscription = null;
    state = const GroupChatControllerState();
  }

  /// Loads the next older page using the [GroupChatControllerState.nextBefore]
  /// cursor and merges it into the front of history.
  Future<void> loadOlder() async {
    final circleId = _circleId;
    final cursor = state.nextBefore;
    if (circleId == null || !state.hasMore || cursor == null) return;
    final lifecycleEpoch = _lifecycleEpoch;
    try {
      final credentials = await _credentials();
      final page = await _api.listMessages(
        token: credentials.token,
        sessionId: credentials.sessionId,
        circleId: circleId,
        before: cursor,
      );
      if (!_isCurrentLifecycle(circleId, lifecycleEpoch)) return;
      state = GroupChatControllerState(
        status: GroupChatStatus.ready,
        readOnly: _readOnly,
        messages: mergeChatMessages(state.messages, page.messages),
        hasMore: page.hasMore,
        nextBefore: page.nextBefore,
        hasUnseen: state.hasUnseen,
        terminalFailures: state.terminalFailures,
      );
      await _markRead(page.messages, circleId);
    } catch (error) {
      if (_isCurrentLifecycle(circleId, lifecycleEpoch) &&
          _isAccessRevoked(error)) {
        await _loseAccess(error.toString());
        return;
      }
      state = state.copyWith(actionErrorMessage: error.toString());
    }
  }

  /// Sends a best-effort ephemeral typing command for the open circle.
  Future<void> setTyping(bool isTyping) async {
    final circleId = _circleId;
    if (circleId == null ||
        state.status != GroupChatStatus.ready ||
        state.readOnly) {
      return;
    }
    if (_realtime case final ChatRealtimePresenceClient realtime) {
      await realtime.sendTyping(circleId: circleId, isTyping: isTyping);
    }
  }

  /// Optimistically appends a pending local message, then replaces it with
  /// the server-authoritative message on REST acceptance. The idempotency key
  /// doubles as the optimistic local id; retries (US2) reuse it.
  ///
  /// Returns true when the server accepted the message or the pending queue
  /// holds it. The thread then shows it with its retry, edit and discard, so
  /// the composer must drop the draft: sending it again would use a new key
  /// and post it twice. False means nothing holds the text but the composer.
  Future<bool> sendText(String content, {String? replyToId}) async {
    final circleId = _circleId;
    if (circleId == null ||
        state.status != GroupChatStatus.ready ||
        state.readOnly) {
      return false;
    }
    if (validateChatText(content) != ChatTextValidation.valid) return false;
    final lifecycleEpoch = _lifecycleEpoch;

    ({String token, String sessionId, String userId}) credentials;
    try {
      credentials = await _credentials();
    } catch (error) {
      if (_isCurrentLifecycle(circleId, lifecycleEpoch)) {
        state = state.copyWith(actionErrorMessage: error.toString());
      }
      return false;
    }
    if (!_isCurrentLifecycle(circleId, lifecycleEpoch)) return false;

    final idempotencyKey = _newIdempotencyKey();
    final optimistic = ChatMessage(
      id: idempotencyKey,
      senderId: credentials.userId,
      circleId: circleId,
      content: content,
      type: ChatMessageType.text,
      sentAt: DateTime.now().toUtc(),
      deliveryStatus: ChatDeliveryStatus.pending,
      replyToId: replyToId,
    );
    state = state.copyWith(
      messages: mergeChatMessages(state.messages, [optimistic]),
      clearActionError: true,
    );
    final envelope = PendingMessageEnvelope(
      idempotencyKey: idempotencyKey,
      circleId: circleId,
      content: content,
      replyToId: replyToId,
      updatedAt: DateTime.now().toUtc(),
    );
    await _pendingStore?.save(envelope);
    if (!_isCurrentLifecycle(circleId, lifecycleEpoch)) return false;
    try {
      final current = await _credentials();
      if (!_isCurrentLifecycle(circleId, lifecycleEpoch) ||
          current.userId != credentials.userId ||
          current.sessionId != credentials.sessionId) {
        return false;
      }
      credentials = current;
    } catch (error) {
      if (!_isCurrentLifecycle(circleId, lifecycleEpoch)) return false;
      state = state.copyWith(actionErrorMessage: error.toString());
      if (_pendingStore == null) return false;
      unawaited(_retry(envelope));
      return true;
    }

    // Transmitted but not yet durably accepted: the local state advances to
    // `sent` (US5-AC2) for the duration of the REST call and any retries.
    state = state.copyWith(messages: _withLocalStatus(idempotencyKey, true));

    try {
      final message = await _post(envelope, credentials);
      if (!_isCurrentLifecycle(circleId, lifecycleEpoch)) return false;
      // Drop the optimistic entry, then merge the server projection; if the
      // realtime echo already arrived, the merge deduplicates by message id.
      state = state.copyWith(
        messages: mergeChatMessages(
          state.messages.where((m) => m.id != idempotencyKey),
          [message],
        ),
        clearActionError: true,
      );
      await _pendingStore?.discard(idempotencyKey);
      return true;
    } catch (error) {
      if (!_isCurrentLifecycle(circleId, lifecycleEpoch)) return false;
      if (_isAccessRevoked(error)) {
        await _loseAccess(error.toString());
        return false;
      }
      state = state.copyWith(actionErrorMessage: error.toString());
      if (_pendingStore == null) {
        state = state.copyWith(
          messages:
              state.messages.where((m) => m.id != idempotencyKey).toList(),
        );
        return false;
      }
      if (_isRetryable(error)) {
        unawaited(_retry(envelope, firstDelay: _retryAfterOverride(error)));
      } else {
        _markTerminal(envelope.idempotencyKey, error);
      }
      return true;
    }
  }

  /// Retries durable pending envelopes using their original idempotency keys.
  /// Call this after reconnect or an explicit user retry; pass
  /// [idempotencyKey] to retry one terminal draft only.
  Future<void> retryPending({String? idempotencyKey}) async {
    final circleId = _circleId;
    final store = _pendingStore;
    if (circleId == null || store == null) return;
    for (final envelope in await store.loadAll()) {
      if (envelope.circleId != circleId) continue;
      if (idempotencyKey != null && envelope.idempotencyKey != idempotencyKey) {
        continue;
      }
      await _retry(envelope);
    }
  }

  /// Sends a terminal pending draft again with changed text and a FRESH
  /// idempotency key: the spec rejects reusing a key for materially different
  /// content, so the edited draft is a new logical send (FR-007 edge case). It
  /// stays a reply, except when the server no longer finds the message it
  /// replies to. Unchanged text the server never refused may have arrived
  /// already, so it keeps its key.
  Future<void> editPending(String idempotencyKey, String content) async {
    if (validateChatText(content) != ChatTextValidation.valid) return;
    final store = _pendingStore;
    final refusal = _refusals.remove(idempotencyKey);
    if (refusal == null &&
        state.messages.any((m) =>
            m.id == idempotencyKey && m.content.trim() == content.trim())) {
      state = state.copyWith(
        terminalFailures: Map<String, String>.of(state.terminalFailures)
          ..remove(idempotencyKey),
        clearActionError: true,
      );
      return retryPending(idempotencyKey: idempotencyKey);
    }
    final newKey = _newIdempotencyKey();
    final keepsReply = refusal != 404;
    PendingMessageEnvelope? edited;
    if (store != null) {
      PendingMessageEnvelope? envelope;
      for (final candidate in await store.loadAll()) {
        if (candidate.idempotencyKey == idempotencyKey) {
          envelope = candidate;
          break;
        }
      }
      if (envelope != null) {
        edited = PendingMessageEnvelope(
          idempotencyKey: newKey,
          circleId: envelope.circleId,
          content: content,
          replyToId: keepsReply ? envelope.replyToId : null,
          updatedAt: DateTime.now().toUtc(),
        );
        await store.save(edited);
        await store.discard(idempotencyKey);
      }
    }
    final failures = Map<String, String>.of(state.terminalFailures)
      ..remove(idempotencyKey);
    state = state.copyWith(
      messages: state.messages
          .map(
            (message) => message.id == idempotencyKey
                ? ChatMessage(
                    id: newKey,
                    senderId: message.senderId,
                    circleId: message.circleId,
                    content: content,
                    type: message.type,
                    sentAt: message.sentAt,
                    deliveryStatus: ChatDeliveryStatus.pending,
                    replyToId: keepsReply ? message.replyToId : null,
                  )
                : message,
          )
          .toList(growable: false),
      terminalFailures: failures,
      clearActionError: true,
    );
    if (edited != null) await _retry(edited, firstDelay: Duration.zero);
  }

  /// Discards a terminal pending draft and its durable local envelope.
  Future<void> discardPending(String idempotencyKey) async {
    await _pendingStore?.discard(idempotencyKey);
    final failures = Map<String, String>.of(state.terminalFailures)
      ..remove(idempotencyKey);
    state = state.copyWith(
      messages: state.messages
          .where((message) => message.id != idempotencyKey)
          .toList(),
      terminalFailures: failures,
      clearActionError: true,
    );
  }

  Future<void> _restorePending(String circleId, String senderId) async {
    final store = _pendingStore;
    if (store == null) return;
    final pending = (await store.loadAll())
        .where((envelope) => envelope.circleId == circleId)
        .map(
          (envelope) => ChatMessage(
            id: envelope.idempotencyKey,
            // The queued draft belongs to the authenticated user: restored
            // items render as own messages with a pending badge (US2-AC1).
            senderId: senderId,
            circleId: circleId,
            content: envelope.content,
            type: ChatMessageType.text,
            sentAt: envelope.updatedAt ?? DateTime.now().toUtc(),
            deliveryStatus: ChatDeliveryStatus.pending,
            replyToId: envelope.replyToId,
          ),
        );
    state = state.copyWith(
      messages: mergeChatMessages(state.messages, pending),
    );
  }

  Future<ChatMessage> _post(
    PendingMessageEnvelope envelope,
    ({String token, String sessionId, String userId}) credentials,
  ) {
    final replyToId = envelope.replyToId;
    return replyToId == null
        ? _api.sendTextMessage(
            token: credentials.token,
            sessionId: credentials.sessionId,
            circleId: envelope.circleId,
            content: envelope.content,
            idempotencyKey: envelope.idempotencyKey,
          )
        : _api.sendReplyMessage(
            token: credentials.token,
            sessionId: credentials.sessionId,
            circleId: envelope.circleId,
            content: envelope.content,
            replyToId: replyToId,
            idempotencyKey: envelope.idempotencyKey,
          );
  }

  Future<void> _sendPending(PendingMessageEnvelope envelope) async {
    final lifecycleEpoch = _lifecycleEpoch;
    final credentials = await _credentials();
    if (!_isCurrentLifecycle(envelope.circleId, lifecycleEpoch)) return;
    state = state.copyWith(
      messages: _withLocalStatus(envelope.idempotencyKey, true),
    );
    final message = await _post(envelope, credentials);
    if (!_isCurrentLifecycle(envelope.circleId, lifecycleEpoch)) return;
    state = state.copyWith(
      messages: mergeChatMessages(
        state.messages.where((m) => m.id != envelope.idempotencyKey),
        [message],
      ),
      clearActionError: true,
    );
    await _pendingStore?.discard(envelope.idempotencyKey);
  }

  /// Maps one local message to the in-flight `sent` state (US5-AC2).
  List<ChatMessage> _withLocalStatus(String id, bool inFlight) => state.messages
      .map(
        (message) => message.id == id
            ? ChatMessage(
                id: message.id,
                senderId: message.senderId,
                circleId: message.circleId,
                content: message.content,
                type: message.type,
                sentAt: message.sentAt,
                deliveryStatus: inFlight
                    ? ChatDeliveryStatus.sent
                    : ChatDeliveryStatus.pending,
                replyToId: message.replyToId,
              )
            : message,
      )
      .toList(growable: false);

  /// The status the server refused each failed draft with. A 404 means that
  /// the message it replies to is gone.
  final _refusals = <String, int>{};

  /// Whether the thread still shows this draft. Editing or discarding it takes
  /// its key away, and its retries must stop.
  bool _isShown(String idempotencyKey) =>
      state.messages.any((message) => message.id == idempotencyKey);

  Future<void> _retry(
    PendingMessageEnvelope envelope, {
    Duration? firstDelay,
  }) async {
    final lifecycleEpoch = _lifecycleEpoch;
    final active = (lifecycleEpoch, envelope.idempotencyKey);
    if (!_activeRetries.add(active)) return;
    var nextDelayOverride = firstDelay;
    try {
      for (final delay in chatRetryDelays) {
        await _retryDelay(nextDelayOverride ?? delay);
        nextDelayOverride = null;
        if (!_isCurrentLifecycle(envelope.circleId, lifecycleEpoch)) return;
        if (!_isShown(envelope.idempotencyKey)) return;
        try {
          await _sendPending(envelope);
          return;
        } catch (error) {
          if (!_isCurrentLifecycle(envelope.circleId, lifecycleEpoch)) return;
          if (!_isShown(envelope.idempotencyKey)) return;
          if (!_isRetryable(error)) {
            _markTerminal(envelope.idempotencyKey, error);
            return;
          }
          // A 429's Retry-After replaces the next scheduled delay, capped
          // at 30 seconds (FR-008).
          nextDelayOverride = _retryAfterOverride(error);
        }
      }
      _markTerminal(envelope.idempotencyKey, 'Retry required');
    } finally {
      _activeRetries.remove(active);
    }
  }

  /// The capped server-advised delay for a rate-limited failure, if any.
  static Duration? _retryAfterOverride(Object error) {
    if (error is! ChatApiException) return null;
    final retryAfter = error.retryAfterSeconds;
    if (retryAfter == null || retryAfter <= 0) return null;
    final advised = Duration(seconds: retryAfter);
    return advised > chatRetryAfterCap ? chatRetryAfterCap : advised;
  }

  void _markTerminal(String idempotencyKey, Object error) {
    if (error case ChatApiException(:final statusCode?)) {
      _refusals[idempotencyKey] = statusCode;
    } else if (_refusals[idempotencyKey] != 404) {
      // This attempt may have arrived, so an earlier refusal no longer counts.
      _refusals.remove(idempotencyKey);
    }
    state = state.copyWith(
      actionErrorMessage: error.toString(),
      terminalFailures: Map<String, String>.of(state.terminalFailures)
        ..[idempotencyKey] = error.toString(),
    );
  }

  static bool _isRetryable(Object error) {
    if (error is ChatApiException) {
      final status = error.statusCode;
      return status == null || status == 429 || status >= 500;
    }
    if (error is! DioException) return false;
    final status = error.response?.statusCode;
    return status == null || status == 429 || status >= 500;
  }

  static bool _isAccessRevoked(Object error) =>
      error is ChatApiException &&
      (error.statusCode == 401 ||
          error.statusCode == 403 ||
          error.statusCode == 404);

  bool _isCurrentLifecycle(String circleId, int lifecycleEpoch) =>
      mounted && _circleId == circleId && _lifecycleEpoch == lifecycleEpoch;

  Future<void> _loseAccess([String? errorMessage]) async {
    _lifecycleEpoch++;
    _refreshGeneration++;
    _circleId = null;
    await _subscription?.cancel();
    _subscription = null;
    if (mounted) {
      state = GroupChatControllerState(
        status: GroupChatStatus.accessLost,
        errorMessage: errorMessage,
        readOnly: _readOnly,
      );
    }
  }

  void handleRealtimeEvent(ChatRealtimeEvent event) {
    presence?.handleRealtimeEvent(event);
    switch (event) {
      case final ChatMessageEvent message:
        final circleId = _circleId;
        if (circleId != null) unawaited(_markRead([message.message], circleId));
        if (state.status == GroupChatStatus.accessLost) return;
        final known = state.messages.any((m) => m.id == event.message.id);
        state = state.copyWith(
          messages: mergeLiveChatMessage(state.messages, event.message),
          hasUnseen: state.hasUnseen ||
              (!_visible && !known && event.message.senderId != _userId),
        );
      case ChatUnknownEvent():
        unawaited(_reconcile());
      case ChatMessageReadEvent():
        // Projected by the presence controller, which says who read a message.
        break;
      case final ChatMessageDeletedEvent deleted:
        _pinsOutdated.add(null);
        state = state.copyWith(
          messages: state.messages.map((message) {
            if (message.id != deleted.messageId) return message;
            final reply = message.replyPreview;
            return ChatMessage(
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
              replyPreview: reply == null
                  ? null
                  : ChatReplyPreviewProjection(
                      id: reply.id,
                      senderName: reply.senderName,
                      preview: '',
                      deleted: true,
                    ),
              deletedAt: deleted.deletedAt,
              readReceipts: message.readReceipts,
            );
          }).toList(growable: false),
        );
      case ChatTypingEvent():
        // Typing is projected by the presence controller; it is not durable
        // group history and must not alter this authoritative message list.
        break;
      case ChatReconnectedEvent():
        unawaited(_recoverAfterReconnect());
    }
  }

  Future<void> _recoverAfterReconnect() async {
    if (state.status == GroupChatStatus.accessLost) return;
    final lifecycleEpoch = _lifecycleEpoch;
    var caughtUp = await _catchUp();
    await retryPending();
    for (final delay in chatCatchUpDelays) {
      if (caughtUp) return;
      await _retryDelay(delay);
      if (!mounted || lifecycleEpoch != _lifecycleEpoch) return;
      caughtUp = await _catchUp();
    }
  }

  /// Loads the newest page and marks what it brought. False when it failed.
  Future<bool> _catchUp() async {
    if (!await _reconcile()) return false;
    final circleId = _circleId;
    if (!mounted || circleId == null) return true;
    unawaited(_markRead(state.messages, circleId));
    return true;
  }

  /// Whether [page] has a message from someone else that arrived after the
  /// history was loaded. An unknown message older than that history is not new:
  /// it only fills the page after another one was deleted.
  bool _hasMissed(List<ChatMessage> page) {
    if (state.status != GroupChatStatus.ready) return false;
    // An unsent message carries the time of this phone, which can be wrong.
    final known = state.messages.where((m) => !isLocalChatMessage(m));
    final knownIds = {for (final message in known) message.id};
    return page.any((message) =>
        message.senderId != _userId &&
        !knownIds.contains(message.id) &&
        (known.isEmpty || known.any((m) => message.sentAt.isAfter(m.sentAt))));
  }

  /// Re-fetches the authoritative first page and merges it over the current
  /// projection, so unknown events and reconnects converge on server truth.
  /// False when the request failed and could succeed later.
  Future<bool> _reconcile() async {
    final circleId = _circleId;
    if (circleId == null) return true;
    final lifecycleEpoch = _lifecycleEpoch;
    final generation = ++_refreshGeneration;
    try {
      final credentials = await _credentials();
      final page = await _api.listMessages(
        token: credentials.token,
        sessionId: credentials.sessionId,
        circleId: circleId,
      );
      if (!_isCurrentLifecycle(circleId, lifecycleEpoch) ||
          generation != _refreshGeneration) {
        return true;
      }
      state = GroupChatControllerState(
        status: GroupChatStatus.ready,
        readOnly: _readOnly,
        messages: reconcileChatMessages(state.messages, page.messages),
        hasMore: page.hasMore,
        nextBefore: page.nextBefore,
        actionErrorMessage: state.actionErrorMessage,
        hasUnseen: state.hasUnseen || (!_visible && _hasMissed(page.messages)),
        terminalFailures: state.terminalFailures,
      );
      _pinsOutdated.add(null);
      return true;
    } catch (error) {
      if (_isAccessRevoked(error) &&
          _isCurrentLifecycle(circleId, lifecycleEpoch) &&
          generation == _refreshGeneration) {
        await _loseAccess(error.toString());
        return true;
      }
      // Best-effort background refresh: failing silently keeps the current
      // projection usable; a reconnect or open() loads it again.
      return false;
    }
  }

  Future<void> _loadInitialPage(int lifecycleEpoch) async {
    final circleId = _circleId;
    if (circleId == null) return;
    final generation = ++_refreshGeneration;
    // A newer refresh replaces this page only once it has shown something:
    // if it failed, this page is all there is.
    bool isOutdated() =>
        generation != _refreshGeneration &&
        state.status != GroupChatStatus.loading;
    try {
      final credentials = await _credentials();
      final page = await _api.listMessages(
        token: credentials.token,
        sessionId: credentials.sessionId,
        circleId: circleId,
      );
      if (!_isCurrentLifecycle(circleId, lifecycleEpoch) || isOutdated()) {
        return;
      }
      state = GroupChatControllerState(
        status: GroupChatStatus.ready,
        readOnly: _readOnly,
        // Merge (never replace): a live event delivered while this page was
        // in flight must survive the snapshot's application (FR-011).
        messages: reconcileChatMessages(state.messages, page.messages),
        hasMore: page.hasMore,
        nextBefore: page.nextBefore,
      );
    } catch (error) {
      if (!_isCurrentLifecycle(circleId, lifecycleEpoch) || isOutdated()) {
        return;
      }
      if (_isAccessRevoked(error)) {
        await _loseAccess(error.toString());
        return;
      }
      state = GroupChatControllerState(
        status: GroupChatStatus.error,
        messages: state.messages,
        errorMessage: error.toString(),
        readOnly: _readOnly,
      );
    }
  }

  static String _newIdempotencyKey() => newChatIdempotencyKey();

  @override
  void dispose() {
    _circleId = null;
    _lifecycleEpoch++;
    _subscription?.cancel();
    unawaited(_pinsOutdated.close());
    super.dispose();
  }
}

/// autoDispose: leaving the chat screen drops the per-circle controller
/// (and its message projection) instead of retaining every visited circle
/// for app lifetime.
final groupChatControllerProvider = StateNotifierProvider.autoDispose
    .family<GroupChatController, GroupChatControllerState, String>((
  ref,
  circleId,
) {
  final auth = ref.watch(authControllerProvider);
  Future<({String token, String sessionId, String userId})>
      credentials() async {
    final identity = ref.read(identityProvider);
    final person = identity.current;
    final sessionId = auth.sessionId;
    if (person == null || person.id != auth.user?.firebaseUid) {
      throw StateError('User not authenticated');
    }
    final token = await identity.token();
    final userId = auth.user?.id;
    if (identity.current?.id != person.id ||
        ref.read(authControllerProvider).sessionId != sessionId ||
        token == null ||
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
  final userId = auth.user?.id;
  return GroupChatController(
    ref.watch(chatApiClientProvider),
    credentials,
    realtime: ref.watch(chatRealtimeClientProvider),
    pendingStore: userId == null
        ? null
        : PendingMessageStore(
            ref.watch(flutterSecureStorageProvider),
            userId: userId,
          ),
    presence: presence,
  );
});
