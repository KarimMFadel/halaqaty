import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_discovery_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_presence_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_safety_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/group_chat_controller.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_api_client.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_realtime_client.dart';
import 'package:halaqaty_mobile/features/progress/application/next_assignment_providers.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_load_controller.dart';
import 'package:halaqaty_mobile/features/progress/domain/next_assignment.dart';

/// The live room keeps its circle chat open (F-020 plan item 7). These give
/// every circle an empty chat that needs no server, so room tests that are not
/// about chat need not build one. [realtime] lets a test send messages in, and
/// [api] records what was marked as read. Nobody has a next assignment, unless
/// the test serves them itself ([servesAssignments]).
List<Override> fakeRoomChatOverrides(
        {FakeRoomChatRealtime? realtime,
        FakeRoomChatApi? api,
        List<String> blockedIds = const [],
        bool servesAssignments = false}) =>
    [
      if (!servesAssignments) ...[
        myAssignmentsProvider.overrideWith((_) => ProgressLoadController(
            (_) async => (content: const <MyAssignment>[], nextCursor: null))),
        circleAssignmentsProvider.overrideWith((_, __) =>
            ProgressLoadController((_) async =>
                (content: const <String, OpenParts>{}, nextCursor: null))),
      ],
      groupChatControllerProvider.overrideWith((ref, circleId) {
        final events = realtime ?? FakeRoomChatRealtime();
        if (realtime == null) ref.onDispose(events.dispose);
        final server = api ?? FakeRoomChatApi();
        Future<({String token, String sessionId, String userId})>
            credentials() async => (
                  token: 'token',
                  sessionId: 'backend-session',
                  userId: 'user-1'
                );
        final presence = ChatPresenceController(server, credentials);
        ref.onDispose(presence.dispose);
        return GroupChatController(server, credentials,
            realtime: events, presence: presence);
      }),
      // Report and block from the people list (T104) need no server.
      chatSafetyControllerProvider.overrideWith((ref) => ChatSafetyController(
          FakeRoomChatApi(blockedIds: blockedIds),
          () async => (
                token: 'token',
                sessionId: 'backend-session',
                userId: 'user-1'
              ))),
      chatDiscoveryControllerProvider.overrideWith((ref, _) =>
          ChatDiscoveryController(
              _NoPins(),
              () async => (
                    token: 'token',
                    sessionId: 'backend-session',
                    userId: 'user-1'
                  ))),
    ];

/// A circle with nothing pinned and nothing found.
class _NoPins implements ChatDiscoveryApi {
  @override
  Future<List<ChatMessage>> listPinnedMessages({
    required String token,
    required String sessionId,
    required String circleId,
  }) async =>
      const [];

  @override
  Future<ChatMessagePage> searchMessages({
    required String token,
    required String sessionId,
    required String circleId,
    required String query,
  }) async =>
      const ChatMessagePage(messages: [], hasMore: false);

  @override
  Future<ChatMessage> sendReply({
    required String token,
    required String sessionId,
    required String circleId,
    required String content,
    required String? replyToId,
  }) =>
      throw UnimplementedError();

  @override
  Future<ChatMessage> pinMessage({
    required String token,
    required String sessionId,
    required String circleId,
    required String messageId,
  }) =>
      throw UnimplementedError();

  @override
  Future<void> unpinMessage({
    required String token,
    required String sessionId,
    required String circleId,
    required String messageId,
  }) =>
      throw UnimplementedError();
}

/// A chat server with no messages that records reads.
class FakeRoomChatApi extends ChatApiClient {
  FakeRoomChatApi({this.blockedIds = const []}) : super(Dio());

  /// The people the block list answers with.
  final List<String> blockedIds;

  /// The circle messages marked as read, in order.
  final readIds = <String>[];

  @override
  Future<List<ChatBlockedPerson>> listBlocks(
          {required String token, required String sessionId}) async =>
      [for (final id in blockedIds) ChatBlockedPerson(userId: id)];

  @override
  Future<void> markMessagesRead({
    required String token,
    required String sessionId,
    required String circleId,
    required List<String> messageIds,
    required String idempotencyKey,
    String? replyToId,
  }) async =>
      readIds.addAll(messageIds);

  @override
  Future<ChatMessagePage> listMessages({
    required String token,
    required String sessionId,
    required String circleId,
    int? limit,
    String? before,
  }) async =>
      const ChatMessagePage(messages: [], hasMore: false);
}

/// Chat events a test can send.
class FakeRoomChatRealtime implements ChatRealtimeClient {
  final _events = StreamController<ChatRealtimeEvent>.broadcast();

  /// Sends [event] to every open chat.
  void emit(ChatRealtimeEvent event) => _events.add(event);

  @override
  Stream<ChatRealtimeEvent> circleChatEvents(String circleId,
          {required String token, required String backendSessionId}) =>
      _events.stream;

  @override
  Future<void> dispose() => _events.close();
}
