import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_presence_controller.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_api_client.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_realtime_client.dart';

void main() {
  ChatPresenceController buildController({ChatApiClient? api}) =>
      ChatPresenceController(
        api ?? ChatApiClient(Dio()),
        () async => (token: 'token', sessionId: 'session', userId: 'me'),
      );

  test('does not submit a read for the sender own message', () async {
    final api = _PresenceApi();
    final controller = buildController(api: api);
    addTearDown(controller.dispose);

    await controller
        .markGroupMessagesRead([_message(senderId: 'me')], 'circle-1');

    expect(api.circleReads, isEmpty);
  });

  test('submits recipient group and direct reads to their contracted routes',
      () async {
    final api = _PresenceApi();
    final controller = buildController(api: api);
    addTearDown(controller.dispose);

    await controller.markGroupMessagesRead([_message()], 'circle-1');
    await controller.markDirectMessagesRead([_message()], 'peer-1');

    expect(api.circleReads, contains('circle-1:message-1'));
    expect(api.directReads, contains('peer-1:message-1'));
  });

  test('marks a message once, however often it is shown', () async {
    final api = _PresenceApi();
    final controller = buildController(api: api);
    addTearDown(controller.dispose);

    await Future.wait([
      controller.markGroupMessagesRead([_message()], 'circle-1'),
      controller.markGroupMessagesRead([_message()], 'circle-1'),
    ]);
    await controller.markGroupMessagesRead([_message()], 'circle-1');
    await controller.markDirectMessagesRead([_message()], 'peer-1');
    await controller.markDirectMessagesRead([_message()], 'peer-1');

    expect(api.circleReads, ['circle-1:message-1']);
    expect(api.directReads, ['peer-1:message-1']);
  });

  test('does not mark a deleted message, which the server refuses', () async {
    final api = _PresenceApi();
    final controller = buildController(api: api);
    addTearDown(controller.dispose);
    final deleted = _message().copyWith(deletedAt: DateTime.utc(2026, 1, 2));

    await controller.markGroupMessagesRead([deleted], 'circle-1');
    await controller.markDirectMessagesRead([deleted], 'peer-1');

    expect([...api.circleReads, ...api.directReads], isEmpty);
  });

  test('a mark that failed throws nothing and is sent again next time',
      () async {
    final api = _PresenceApi()..failure = StateError('socket reset');
    final controller = buildController(api: api);
    addTearDown(controller.dispose);

    await controller.markGroupMessagesRead([_message()], 'circle-1');
    await controller.markDirectMessagesRead([_message()], 'peer-1');
    expect(api.circleReads, isEmpty);
    expect(api.directReads, isEmpty);

    api.failure = null;
    await controller.markGroupMessagesRead([_message()], 'circle-1');
    await controller.markDirectMessagesRead([_message()], 'peer-1');
    expect(api.circleReads, hasLength(1));
    expect(api.directReads, hasLength(1));
  });

  test('one request marks all messages of others, at most 100 at a time',
      () async {
    final api = _PresenceApi();
    final controller = buildController(api: api);
    addTearDown(controller.dispose);
    final page = [
      _message(id: 'mine', senderId: 'me'),
      _message(id: 'deleted').copyWith(deletedAt: DateTime.utc(2026, 1, 2)),
      for (var i = 0; i < 49; i++) _message(id: 'm$i'),
    ];

    await controller.markGroupMessagesRead(page, 'circle-1');
    await controller.markGroupMessagesRead(page, 'circle-1');
    expect(api.requestSizes, [49]);
    expect(api.circleReads, isNot(contains('circle-1:mine')));

    await controller.markDirectMessagesRead(
        [for (var i = 0; i < 150; i++) _message(id: 'd$i')], 'peer-1');
    expect(api.requestSizes, [49, 100, 50]);
    expect(api.directReads.toSet(), hasLength(150));
  });

  test('one read event tells about every message it lists', () {
    final controller = buildController();
    addTearDown(controller.dispose);
    final readAt = DateTime.utc(2026, 1, 1, 10);
    void read(List<String> messageIds) =>
        controller.handleRealtimeEvent(ChatMessageReadEvent(
            eventId: messageIds.join(),
            messageIds: messageIds,
            readerId: 'reader',
            readAt: readAt));

    read(['m2']);
    read(['m3', 'm2', 'm1']);

    for (final id in ['m1', 'm2', 'm3']) {
      expect(controller.readReceiptsFor(_message(id: id)), hasLength(1),
          reason: id);
    }
    expect(controller.readReceiptsFor(_message(id: 'm4')), isEmpty);
  });

  test('T101: read receipts merge history with live reads, oldest first', () {
    final controller = buildController();
    addTearDown(controller.dispose);
    final message = ChatMessage(
      id: 'message-1',
      senderId: 'me',
      circleId: 'circle-1',
      content: 'نص',
      type: ChatMessageType.text,
      sentAt: DateTime.utc(2026, 1, 1),
      deliveryStatus: ChatDeliveryStatus.read,
      readReceipts: [
        ChatReadReceipt(readerId: 'b', readAt: DateTime.utc(2026, 1, 1, 9, 5)),
        ChatReadReceipt(readerId: null, readAt: DateTime.utc(2026, 1, 1, 9, 1)),
      ],
    );
    for (final (reader, minute) in [('a', 3), ('b', 6)]) {
      controller.handleRealtimeEvent(ChatMessageReadEvent(
        eventId: 'read-$reader',
        messageIds: ['message-1'],
        readerId: reader,
        readAt: DateTime.utc(2026, 1, 1, 9, minute),
      ));
    }

    final receipts = controller.readReceiptsFor(message);
    expect(receipts.map((r) => r.readerId), [null, 'a', 'b']);
    expect(receipts.last.readAt, DateTime.utc(2026, 1, 1, 9, 5),
        reason: 'history wins for a reader it already has');
  });

  test('keeps group read details and deduplicates repeated reader facts', () {
    final controller = buildController();
    addTearDown(controller.dispose);
    final at = DateTime.utc(2026, 1, 1);
    final firstRead = ChatMessageReadEvent(
        eventId: 'read-1',
        messageIds: ['message-1'],
        readerId: 'reader-1',
        readAt: at);
    controller.handleRealtimeEvent(firstRead);
    controller.handleRealtimeEvent(ChatMessageReadEvent(
        eventId: 'read-2',
        messageIds: ['message-1'],
        readerId: 'reader-2',
        readAt: at.add(const Duration(minutes: 1))));
    controller.handleRealtimeEvent(firstRead);

    expect(
      controller.state.readReceipts['message-1']
          ?.map((receipt) => (receipt.readerId, receipt.readAt)),
      [
        ('reader-1', at),
        ('reader-2', at.add(const Duration(minutes: 1))),
      ],
    );
  });

  test('typing stop removes the indicator before its expiry', () {
    final controller = buildController();
    addTearDown(controller.dispose);
    final expires = DateTime.now().add(const Duration(seconds: 5));
    controller.handleRealtimeEvent(ChatTypingEvent(
        eventId: 'typing-1',
        userId: 'user-1',
        circleId: 'circle-1',
        isTyping: true,
        expiresAt: expires));
    expect(controller.state.typing, hasLength(1));
    controller.handleRealtimeEvent(ChatTypingEvent(
        eventId: 'typing-stop-1',
        userId: 'user-1',
        circleId: 'circle-1',
        isTyping: false,
        expiresAt: expires));
    expect(controller.state.typing, isEmpty);
  });

  testWidgets('typing expires after the server five-second lifetime',
      (tester) async {
    final controller = buildController();
    addTearDown(controller.dispose);
    controller.handleRealtimeEvent(ChatTypingEvent(
        eventId: 'typing-1',
        userId: 'user-1',
        circleId: 'circle-1',
        isTyping: true,
        expiresAt: DateTime.now().add(const Duration(seconds: 5))));

    await tester.pump(const Duration(seconds: 4));
    expect(controller.state.typing, hasLength(1));
    await tester.pump(const Duration(seconds: 1));
    expect(controller.state.typing, isEmpty);
  });

  test('keeps group and direct typing projections separate', () {
    final controller = buildController();
    addTearDown(controller.dispose);
    final expiry = DateTime.now().add(const Duration(seconds: 5));

    controller.handleRealtimeEvent(ChatTypingEvent(
        eventId: 'group-typing',
        userId: 'user-1',
        circleId: 'circle-1',
        isTyping: true,
        expiresAt: expiry));
    controller.handleRealtimeEvent(ChatTypingEvent(
        eventId: 'direct-typing',
        userId: 'user-1',
        dmPeerId: 'peer-1',
        isTyping: true,
        expiresAt: expiry));

    expect(controller.state.typing, hasLength(2));
  });
}

ChatMessage _message({String id = 'message-1', String senderId = 'other'}) =>
    ChatMessage(
      id: id,
      senderId: senderId,
      circleId: 'circle-1',
      content: 'text',
      type: ChatMessageType.text,
      sentAt: DateTime.utc(2026),
      deliveryStatus: ChatDeliveryStatus.delivered,
    );

class _PresenceApi extends ChatApiClient {
  _PresenceApi() : super(Dio());

  final circleReads = <String>[];
  final directReads = <String>[];
  final requestSizes = <int>[];
  Object? failure;

  @override
  Future<void> markMessagesRead({
    required String token,
    required String sessionId,
    required String circleId,
    required List<String> messageIds,
    required String idempotencyKey,
  }) async {
    if (failure case final failure?) throw failure;
    requestSizes.add(messageIds.length);
    circleReads.addAll(messageIds.map((id) => '$circleId:$id'));
  }

  @override
  Future<void> markDirectMessagesRead({
    required String token,
    required String sessionId,
    required String userId,
    required List<String> messageIds,
    required String idempotencyKey,
  }) async {
    if (failure case final failure?) throw failure;
    requestSizes.add(messageIds.length);
    directReads.addAll(messageIds.map((id) => '$userId:$id'));
  }
}
