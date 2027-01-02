import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/identity/identity_provider.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_moderation_controller.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_api_client.dart';

/// The caller's blocks (F-004 T102, ADR-042). The server already hides a
/// blocked person's messages; the app also drops them at once after a block,
/// before the conversation reloads.
class ChatSafetyState {
  const ChatSafetyState(
      {this.blocked = const [], this.loaded = false, this.failed = false});

  final List<ChatBlockedPerson> blocked;

  /// Whether the list came from the server at least once.
  final bool loaded;

  /// Whether the last load failed, so the list may be out of date.
  final bool failed;

  bool isBlocked(String userId) =>
      blocked.any((person) => person.userId == userId);
}

/// Reports and blocks. Every action answers true on success and false on any
/// failure; the screen shows the outcome.
class ChatSafetyController extends StateNotifier<ChatSafetyState> {
  ChatSafetyController(this._api, this._credentials)
      : super(const ChatSafetyState());

  final ChatSafetyApi _api;
  final ChatModerationCredentials _credentials;

  /// Loads the block list; chat screens call it when they open. A failure
  /// keeps what is known and sets [ChatSafetyState.failed].
  Future<void> load() async {
    try {
      final credentials = await _credentials();
      // Screens call this while they build, so the state changes only after
      // the first wait.
      if (mounted && state.failed) {
        state = ChatSafetyState(blocked: state.blocked, loaded: state.loaded);
      }
      final blocked = await _api.listBlocks(
          token: credentials.token, sessionId: credentials.sessionId);
      if (mounted) {
        state =
            ChatSafetyState(blocked: List.unmodifiable(blocked), loaded: true);
      }
    } catch (_) {
      if (mounted) {
        state = ChatSafetyState(
            blocked: state.blocked, loaded: state.loaded, failed: true);
      }
    }
  }

  Future<bool> reportMessage(String messageId, ChatReportReason reason,
          {String note = ''}) =>
      _attempt((token, sessionId) => _api.reportMessage(
          token: token,
          sessionId: sessionId,
          messageId: messageId,
          reason: reason,
          note: note));

  Future<bool> reportPerson(String userId, ChatReportReason reason,
          {String note = ''}) =>
      _attempt((token, sessionId) => _api.reportPerson(
          token: token,
          sessionId: sessionId,
          userId: userId,
          reason: reason,
          note: note));

  Future<bool> block(String userId, {String? displayName}) async {
    final done = await _attempt((token, sessionId) =>
        _api.blockUser(token: token, sessionId: sessionId, userId: userId));
    if (done && mounted && !state.isBlocked(userId)) {
      state = ChatSafetyState(
        blocked: List.unmodifiable([
          ChatBlockedPerson(userId: userId, displayName: displayName),
          ...state.blocked,
        ]),
        loaded: state.loaded,
      );
    }
    return done;
  }

  Future<bool> unblock(String userId) async {
    final done = await _attempt((token, sessionId) =>
        _api.unblockUser(token: token, sessionId: sessionId, userId: userId));
    if (done && mounted) {
      state = ChatSafetyState(
        blocked: List.unmodifiable(
            state.blocked.where((person) => person.userId != userId)),
        loaded: state.loaded,
      );
    }
    return done;
  }

  Future<bool> _attempt(
      Future<void> Function(String token, String sessionId) action) async {
    try {
      final credentials = await _credentials();
      await action(credentials.token, credentials.sessionId);
      return true;
    } catch (_) {
      return false;
    }
  }
}

final chatSafetyControllerProvider =
    StateNotifierProvider<ChatSafetyController, ChatSafetyState>((ref) {
  // Only a change of account or session starts a fresh list; other auth
  // changes (loading, errors) keep it.
  ref.watch(
      authControllerProvider.select((auth) => (auth.sessionId, auth.user?.id)));
  Future<({String token, String sessionId, String userId})>
      credentials() async {
    final auth = ref.read(authControllerProvider);
    final token = await ref.read(identityProvider).token();
    final sessionId = auth.sessionId;
    final userId = auth.user?.id;
    if (token == null || token.isEmpty || sessionId == null || userId == null) {
      throw StateError('User not authenticated');
    }
    return (token: token, sessionId: sessionId, userId: userId);
  }

  return ChatSafetyController(ref.watch(chatApiClientProvider), credentials);
});
