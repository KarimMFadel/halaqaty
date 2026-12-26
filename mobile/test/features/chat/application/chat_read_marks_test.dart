import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';
import 'package:halaqaty_mobile/features/chat/application/direct_chat_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/group_chat_controller.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_api_client.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_realtime_client.dart';

import '../../../helpers/stub_auth_notifier.dart';

ChatMessage _message(String id, {String? circleId, String? dmPeerId}) =>
    ChatMessage(
      id: id,
      senderId: 'peer',
      circleId: circleId,
      dmPeerId: dmPeerId,
      content: 'نص',
      type: ChatMessageType.text,
      sentAt: DateTime.utc(2026, 9, 3),
      deliveryStatus: ChatDeliveryStatus.delivered,
    );

class _Api extends ChatApiClient {
  _Api() : super(Dio());

  /// One entry for each request.
  final reads = <String>[];

  @override
  Future<ChatMessagePage> listMessages({
    required String token,
    required String sessionId,
    required String circleId,
    int? limit,
    String? before,
  }) async =>
      ChatMessagePage(messages: [
        _message('group-2', circleId: circleId),
        _message('group-1', circleId: circleId),
      ], hasMore: false);

  @override
  Future<ChatMessagePage> listDirectMessages({
    required String token,
    required String sessionId,
    required String userId,
    int? limit,
    String? before,
  }) async =>
      ChatMessagePage(messages: [
        _message('direct-2', dmPeerId: 'me'),
        _message('direct-1', dmPeerId: 'me'),
      ], hasMore: false);

  @override
  Future<void> markMessagesRead({
    required String token,
    required String sessionId,
    required String circleId,
    required List<String> messageIds,
    required String idempotencyKey,
  }) async =>
      reads.add('$sessionId:${messageIds.join('+')}');

  @override
  Future<void> markDirectMessagesRead({
    required String token,
    required String sessionId,
    required String userId,
    required List<String> messageIds,
    required String idempotencyKey,
  }) async =>
      reads.add('$sessionId:${messageIds.join('+')}');
}

class _Realtime implements ChatRealtimeClient, ChatRealtimePresenceClient {
  @override
  Stream<ChatRealtimeEvent> circleChatEvents(String circleId,
          {required String token, required String backendSessionId}) =>
      const Stream.empty();

  @override
  Stream<ChatRealtimeEvent> directChatEvents(String peerId,
          {required String token, required String backendSessionId}) =>
      const Stream.empty();

  @override
  Future<void> sendTyping(
      {String? circleId, String? dmPeerId, required bool isTyping}) async {}

  @override
  Future<void> dispose() async {}
}

class _FirebaseUser extends Fake implements User {
  _FirebaseUser(this.uid);

  @override
  final String uid;

  @override
  Future<String> getIdToken([bool forceRefresh = false]) async => 'token';
}

class _FirebaseAuth extends Fake implements FirebaseAuth {
  @override
  User? currentUser;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
      'opening a chat sends one read request in an app run, and one more for '
      'a new account', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final api = _Api();
    final firebase = _FirebaseAuth();
    final auth = StubAuthNotifier();
    void signIn(String id) {
      firebase.currentUser = _FirebaseUser('firebase-$id');
      auth
        ..becomeAuthenticated('session-$id')
        ..learnUser(BackendUser(
          id: id,
          firebaseUid: 'firebase-$id',
          preferredLanguage: 'ar',
          createdAt: DateTime.utc(2026),
        ));
    }

    signIn('first');
    final container = ProviderContainer(overrides: [
      authControllerProvider.overrideWith((_) => auth),
      firebaseAuthProvider.overrideWithValue(firebase),
      chatApiClientProvider.overrideWithValue(api),
      chatRealtimeClientProvider.overrideWithValue(_Realtime()),
    ]);
    addTearDown(container.dispose);

    /// Opens both chats as their pages do, then leaves them.
    Future<void> openAndLeaveChats() async {
      final group =
          container.listen(groupChatControllerProvider('circle'), (_, __) {});
      final direct =
          container.listen(directChatControllerProvider('peer'), (_, __) {});
      await container
          .read(groupChatControllerProvider('circle').notifier)
          .open('circle');
      await container
          .read(directChatControllerProvider('peer').notifier)
          .open('peer');
      await pumpEventQueue();
      group.close();
      direct.close();
      await pumpEventQueue();
    }

    await openAndLeaveChats();
    await openAndLeaveChats();
    expect(
        api.reads,
        unorderedEquals([
          'session-first:group-2+group-1',
          'session-first:direct-2+direct-1'
        ]));

    api.reads.clear();
    auth.becomeUnauthenticated();
    signIn('second');
    await openAndLeaveChats();
    expect(
        api.reads,
        unorderedEquals([
          'session-second:group-2+group-1',
          'session-second:direct-2+direct-1'
        ]));
  });
}
