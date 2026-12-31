import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_discovery_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_presence_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/direct_chat_controller.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_api_client.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_realtime_client.dart';

const _peerId = '22222222-2222-2222-2222-222222222222';

ChatMessage _directMessage(String id,
        {ChatMessageType type = ChatMessageType.text,
        String? mediaUrl,
        String dmPeerId = _peerId,
        ChatDeliveryStatus status = ChatDeliveryStatus.delivered}) =>
    ChatMessage(
      id: id,
      senderId: '33333333-3333-3333-3333-333333333333',
      circleId: null,
      dmPeerId: dmPeerId,
      content: 'سلام',
      type: type,
      sentAt: DateTime.utc(2026, 9, 3),
      deliveryStatus: status,
      mediaUrl: mediaUrl,
    );

void main() {
  test('keeps a realtime message received while history is loading', () async {
    final history = Completer<ChatMessagePage>();
    final api = _FakeDirectApi()..nextPage = history.future;
    final realtime = _FakeDirectRealtimeClient();
    final controller = DirectChatController(
      api,
      () async => (token: 'token', sessionId: 'session', userId: 'user'),
      realtime: realtime,
    );
    addTearDown(controller.dispose);

    final opening = controller.open(_peerId);
    await Future<void>.delayed(Duration.zero);
    realtime.emit(ChatMessageEvent(
      eventId: 'live-during-open',
      message: _directMessage('live-during-open'),
    ));
    history.complete(const ChatMessagePage(messages: [], hasMore: false));
    await opening;

    expect(controller.state.messages.map((message) => message.id),
        ['live-during-open']);
  });

  test('projects incoming direct messages addressed to the current user',
      () async {
    final api = _FakeDirectApi()
      ..pages.add(const ChatMessagePage(messages: [], hasMore: false));
    final controller = DirectChatController(
      api,
      () async => (token: 'token', sessionId: 'session', userId: 'user'),
    );
    addTearDown(controller.dispose);
    await controller.open(_peerId);
    controller.handleRealtimeEvent(ChatMessageEvent(
      eventId: 'incoming-event',
      message: ChatMessage(
        id: 'incoming',
        senderId: _peerId,
        circleId: null,
        dmPeerId: 'user',
        content: 'سلام',
        type: ChatMessageType.text,
        sentAt: DateTime.utc(2026, 9, 3),
        deliveryStatus: ChatDeliveryStatus.delivered,
      ),
    ));
    expect(
        controller.state.messages.map((message) => message.id), ['incoming']);
  });

  group('read marks', () {
    late _FakeDirectApi api;
    late _FakeDirectRealtimeClient realtime;
    late ChatPresenceController presence;
    late DirectChatController controller;

    setUp(() {
      api = _FakeDirectApi();
      realtime = _FakeDirectRealtimeClient();
      presence = ChatPresenceController(
        api,
        () async => (token: 'token', sessionId: 'session', userId: 'user'),
      );
      controller = DirectChatController(
        api,
        () async => (token: 'token', sessionId: 'session', userId: 'user'),
        realtime: realtime,
        presence: presence,
        retryDelay: (_) async {},
      );
      addTearDown(() {
        controller.dispose();
        presence.dispose();
      });
    });

    test('a reconnect during the first load catches up once it is there',
        () async {
      final firstPage = Completer<ChatMessagePage>();
      api.nextPage = firstPage.future;
      final opening = controller.open(_peerId);
      await pumpEventQueue();
      realtime.emit(const ChatReconnectedEvent(eventId: 'reconnected'));
      api.pages.add(ChatMessagePage(
          messages: [_directMessage('sent', status: ChatDeliveryStatus.read)],
          hasMore: false));
      firstPage.complete(
          ChatMessagePage(messages: [_directMessage('sent')], hasMore: false));
      await opening;
      await pumpEventQueue();

      expect(controller.state.messages.single.deliveryStatus,
          ChatDeliveryStatus.read);
      expect(api.listCalls, 2);
    });

    test('catching up after a reconnect is tried again when it fails',
        () async {
      api.pages.add(
          ChatMessagePage(messages: [_directMessage('sent')], hasMore: false));
      await controller.open(_peerId);
      api
        ..listFailuresLeft = 2
        ..pages.add(ChatMessagePage(
            messages: [_directMessage('sent', status: ChatDeliveryStatus.read)],
            hasMore: false));

      realtime.emit(const ChatReconnectedEvent(eventId: 'reconnected'));
      await pumpEventQueue();

      expect(controller.state.messages.single.deliveryStatus,
          ChatDeliveryStatus.read);
      expect(api.listCalls, 4);
    });

    test('a read event updates the mark of that message without a reload',
        () async {
      api.pages.add(
          ChatMessagePage(messages: [_directMessage('sent')], hasMore: false));
      await controller.open(_peerId);

      realtime.emit(ChatMessageReadEvent(
        eventId: 'read-active',
        messageIds: ['sent'],
        readerId: _peerId,
        readAt: DateTime.utc(2026, 9, 3, 12),
      ));
      await pumpEventQueue();

      expect(
          presence
              .readReceiptsFor(controller.state.messages.single)
              .map((receipt) => receipt.readerId),
          [_peerId]);
      expect(api.listCalls, 1);
    });

    test('a read event that overtakes the answer to the send is kept',
        () async {
      api.pages.add(const ChatMessagePage(messages: [], hasMore: false));
      await controller.open(_peerId);

      realtime.emit(ChatMessageReadEvent(
        eventId: 'early-read',
        messageIds: ['server-message'],
        readerId: _peerId,
        readAt: DateTime.utc(2026, 9, 3, 12),
      ));
      await controller.sendText('سلام');

      expect(presence.readReceiptsFor(controller.state.messages.single),
          hasLength(1));
    });

    test('a failed mark hides neither the conversation nor older messages',
        () async {
      api
        ..readFailure = const ChatApiException(
            statusCode: 403, code: 'forbidden', message: 'forbidden')
        ..pages.add(ChatMessagePage(
            messages: [_directMessage('new')],
            hasMore: true,
            nextBefore: 'cursor'))
        ..pages.add(
            ChatMessagePage(messages: [_directMessage('old')], hasMore: false));

      await controller.open(_peerId);
      expect(controller.state.status, DirectChatStatus.ready);
      await controller.loadOlder();

      expect(controller.state.status, DirectChatStatus.ready);
      expect(controller.state.errorMessage, isNull);
      expect(controller.state.messages.map((m) => m.id),
          unorderedEquals(['new', 'old']));
    });

    test('a reconnect shows what was read meanwhile and reads what arrived',
        () async {
      api
        ..pages.add(ChatMessagePage(
            messages: [_directMessage('known')], hasMore: false))
        ..pages.add(ChatMessagePage(messages: [
          _directMessage('missed'),
          _directMessage('known', status: ChatDeliveryStatus.read),
        ], hasMore: false));
      await controller.open(_peerId);
      expect(api.readIds, ['known']);

      realtime.emit(const ChatReconnectedEvent(eventId: 'reconnected'));
      await pumpEventQueue();

      final status = {
        for (final message in controller.state.messages)
          message.id: message.deliveryStatus
      };
      expect(status, {
        'missed': ChatDeliveryStatus.delivered,
        'known': ChatDeliveryStatus.read,
      });
      expect(api.readIds, ['known', 'missed']);
    });
  });

  test('cross-peer direct events do not alter the active thread', () async {
    const otherPeerId = '44444444-4444-4444-4444-444444444444';
    final api = _FakeDirectApi()
      ..pages.add(ChatMessagePage(
          messages: [_directMessage('active')], hasMore: false));
    final realtime = _FakeDirectRealtimeClient();
    final presence = ChatPresenceController(
      api,
      () async => (token: 'token', sessionId: 'session', userId: 'user'),
    );
    final controller = DirectChatController(
      api,
      () async => (token: 'token', sessionId: 'session', userId: 'user'),
      realtime: realtime,
      presence: presence,
    );
    addTearDown(() {
      controller.dispose();
      presence.dispose();
    });

    await controller.open(_peerId);
    realtime
      ..emit(ChatMessageEvent(
          eventId: 'other-message',
          message: _directMessage('other-message', dmPeerId: otherPeerId)))
      ..emit(ChatMessageReadEvent(
          eventId: 'other-read',
          messageIds: ['other-message'],
          readerId: otherPeerId,
          readAt: DateTime.utc(2026, 9, 3, 12)))
      ..emit(ChatTypingEvent(
          eventId: 'other-typing',
          userId: otherPeerId,
          dmPeerId: otherPeerId,
          isTyping: true,
          expiresAt: DateTime.utc(2026, 9, 3, 12, 0, 5)));
    await Future<void>.delayed(Duration.zero);

    expect(controller.state.messages.map((message) => message.id), ['active']);
    expect(api.listCalls, 1);
    expect(presence.readReceiptsFor(controller.state.messages.single), isEmpty);
    expect(presence.state.typing, isEmpty);
  });

  test('projects deletion events as an idempotent redaction', () async {
    final message =
        _directMessage('deleted', mediaUrl: 'https://media').copyWith(
      pinnedAt: DateTime.utc(2026, 9, 3, 12),
      replyPreview: const ChatReplyPreviewProjection(
        id: 'reply',
        senderName: 'A',
        preview: 'quoted',
        deleted: false,
      ),
    );
    final api = _FakeDirectApi()
      ..pages.add(ChatMessagePage(messages: [message], hasMore: false));
    final realtime = _FakeDirectRealtimeClient();
    final controller = DirectChatController(
      api,
      () async => (token: 'token', sessionId: 'session', userId: 'user'),
      realtime: realtime,
    );
    addTearDown(controller.dispose);

    await controller.open(_peerId);
    final event = ChatMessageDeletedEvent(
      eventId: 'deleted-event',
      messageId: 'deleted',
      deletedAt: DateTime.utc(2026, 9, 3, 12, 1),
    );
    realtime.emit(event);
    realtime.emit(event);
    await Future<void>.delayed(Duration.zero);

    final deleted = controller.state.messages.single;
    expect(deleted.content, isEmpty);
    expect(deleted.mediaUrl, isNull);
    expect(deleted.pinnedAt, isNull);
    expect(deleted.replyPreview?.preview, isEmpty);
    expect(deleted.replyPreview?.deleted, isTrue);
    expect(deleted.deletedAt, event.deletedAt);
  });

  test('dispose cancels the active direct realtime subscription', () async {
    final api = _FakeDirectApi()
      ..pages.add(const ChatMessagePage(messages: [], hasMore: false));
    final realtime = _FakeDirectRealtimeClient();
    final controller = DirectChatController(
      api,
      () async => (token: 'token', sessionId: 'session', userId: 'user'),
      realtime: realtime,
    );

    await controller.open(_peerId);
    controller.dispose();
    await Future<void>.delayed(Duration.zero);

    expect(realtime.cancelled, isTrue);
  });

  test(
      'opens a direct authenticated realtime stream for read and typing updates',
      () async {
    final api = _FakeDirectApi()
      ..pages.add(const ChatMessagePage(messages: [], hasMore: false));
    final realtime = _FakeDirectRealtimeClient();
    final controller = DirectChatController(
      api,
      () async => (token: 'token', sessionId: 'session', userId: 'user'),
      realtime: realtime,
    );
    addTearDown(controller.dispose);

    await controller.open(_peerId);
    await controller.setTyping(true);

    expect(realtime.directPeerIds, [_peerId]);
    expect(realtime.typingPeers, [_peerId]);
  });

  test('open restores eligible pair history and send uses the peer route',
      () async {
    final api = _FakeDirectApi()
      ..pages.add(const ChatMessagePage(messages: [], hasMore: false));
    final controller = DirectChatController(
      api,
      () async => (
        token: 'token',
        sessionId: 'session',
        userId: '33333333-3333-3333-3333-333333333333'
      ),
    );
    addTearDown(controller.dispose);

    await controller.open(_peerId);
    expect(controller.state.status, DirectChatStatus.ready);
    expect(await controller.sendText('رسالة خاصة'), isTrue);
    expect(api.sentPeerIds, [_peerId]);
  });

  test('T100: a chosen reply target is sent as a reply, then cleared',
      () async {
    final api = _FakeDirectApi()
      ..pages.add(ChatMessagePage(
          messages: [_directMessage('target')], hasMore: false));
    final controller = DirectChatController(
      api,
      () async => (token: 'token', sessionId: 'session', userId: 'user'),
    );
    addTearDown(controller.dispose);
    await controller.open(_peerId);

    controller.selectReplyTarget(const ChatReplyPreview(
        id: 'target', senderName: 'Amina', preview: 'سلام', deleted: false));
    expect(await controller.sendText('وعليكم السلام'), isTrue);

    expect(api.replyTargets, ['target']);
    expect(api.sentPeerIds, [_peerId]);
    expect(controller.state.replyTarget, isNull);

    expect(await controller.sendText('رسالة'), isTrue);
    expect(api.replyTargets, ['target'], reason: 'plain text after a reply');
  });

  test('T100: a live echo keeps the name and reply history gave it', () async {
    final named = ChatMessage(
      id: 'reply',
      senderId: 'peer',
      circleId: null,
      dmPeerId: 'user',
      content: 'نعم',
      type: ChatMessageType.text,
      sentAt: DateTime.utc(2026, 9, 3),
      deliveryStatus: ChatDeliveryStatus.delivered,
      senderName: 'Amina',
      replyToId: 'target',
      replyPreview: const ChatReplyPreviewProjection(
          id: 'target', senderName: 'Me', preview: 'سؤال', deleted: false),
    );
    final api = _FakeDirectApi()
      ..pages.add(ChatMessagePage(messages: [named], hasMore: false));
    final realtime = _FakeDirectRealtimeClient();
    final controller = DirectChatController(
      api,
      () async => (token: 'token', sessionId: 'session', userId: 'user'),
      realtime: realtime,
    );
    addTearDown(controller.dispose);
    await controller.open(_peerId);

    controller.handleRealtimeEvent(ChatMessageEvent(
      eventId: 'echo',
      message: ChatMessage(
        id: 'reply',
        senderId: 'peer',
        circleId: null,
        dmPeerId: _peerId,
        content: 'نعم',
        type: ChatMessageType.text,
        sentAt: DateTime.utc(2026, 9, 3),
        deliveryStatus: ChatDeliveryStatus.delivered,
      ),
    ));
    controller.handleRealtimeEvent(ChatMessageEvent(
      eventId: 'new',
      message: ChatMessage(
        id: 'later',
        senderId: 'peer',
        circleId: null,
        dmPeerId: _peerId,
        content: 'ثم',
        type: ChatMessageType.text,
        sentAt: DateTime.utc(2026, 9, 3, 1),
        deliveryStatus: ChatDeliveryStatus.delivered,
      ),
    ));

    final byId = {for (final m in controller.state.messages) m.id: m};
    expect(byId['reply']!.replyPreview?.preview, 'سؤال');
    expect(byId['reply']!.senderName, 'Amina');
    expect(byId['later']!.senderName, 'Amina');
  });

  test('T100: deleting the chosen reply target redacts it', () async {
    final api = _FakeDirectApi()
      ..pages.add(ChatMessagePage(
          messages: [_directMessage('target')], hasMore: false));
    final controller = DirectChatController(
      api,
      () async => (token: 'token', sessionId: 'session', userId: 'user'),
    );
    addTearDown(controller.dispose);
    await controller.open(_peerId);
    controller.selectReplyTarget(const ChatReplyPreview(
        id: 'target', senderName: 'Amina', preview: 'سلام', deleted: false));

    controller.handleRealtimeEvent(ChatMessageDeletedEvent(
        eventId: 'del', messageId: 'target', deletedAt: DateTime.utc(2026)));

    expect(controller.state.replyTarget?.deleted, isTrue);
    expect(controller.state.replyTarget?.preview, '');
  });

  test('a denied pair becomes an access-lost state with safe copy', () async {
    final api = _FakeDirectApi()
      ..openError = const ChatApiException(
          statusCode: 403, code: 'ERR_FORBIDDEN', message: 'private detail');
    final controller = DirectChatController(
      api,
      () async => (token: 'token', sessionId: 'session', userId: 'user'),
    );
    addTearDown(controller.dispose);

    await controller.open(_peerId);
    expect(controller.state.status, DirectChatStatus.accessLost);
    expect(controller.state.errorMessage, isNot(contains('private detail')));
  });

  test('losing eligibility during send clears access and history', () async {
    final api = _FakeDirectApi()
      ..pages.add(ChatMessagePage(
          messages: [_directMessage('existing')], hasMore: false))
      ..sendError = const ChatApiException(
        statusCode: 403,
        code: 'ERR_FORBIDDEN',
        message: 'relationship no longer qualifies',
      );
    final controller = DirectChatController(
      api,
      () async => (token: 'token', sessionId: 'session', userId: 'user'),
    );
    addTearDown(controller.dispose);

    await controller.open(_peerId);
    expect(await controller.sendText('blocked after removal'), isFalse);
    expect(controller.state.status, DirectChatStatus.accessLost);
    expect(controller.state.messages, isEmpty);
    expect(controller.state.errorMessage, 'This conversation is unavailable');
  });

  test('restored history keeps media and older-page continuity', () async {
    final api = _FakeDirectApi()
      ..pages.add(ChatMessagePage(
        messages: [
          _directMessage('media',
              type: ChatMessageType.image, mediaUrl: 'https://media.example/1'),
        ],
        hasMore: true,
        nextBefore: 'older',
      ))
      ..pages.add(ChatMessagePage(
        messages: [_directMessage('older')],
        hasMore: false,
      ));
    final controller = DirectChatController(
      api,
      () async => (token: 'token', sessionId: 'session', userId: 'user'),
    );
    addTearDown(controller.dispose);

    await controller.open(_peerId);
    await controller.loadOlder();

    expect(controller.state.status, DirectChatStatus.ready);
    expect(controller.state.messages.map((message) => message.id),
        containsAll(<String>['media', 'older']));
    expect(
      controller.state.messages
          .singleWhere((message) => message.id == 'media')
          .mediaUrl,
      'https://media.example/1',
    );
  });

  group('a direct message sent again after a lost answer', () {
    late _FakeDirectApi api;
    late DirectChatController controller;

    setUp(() async {
      api = _FakeDirectApi()
        ..pages.add(const ChatMessagePage(messages: [], hasMore: false));
      controller = DirectChatController(
        api,
        () async => (token: 'token', sessionId: 'session', userId: 'user'),
      );
      addTearDown(controller.dispose);
      await controller.open(_peerId);
      api.sendError = StateError('no answer');
      await controller.sendText('سلام');
    });

    test('keeps its key until the server accepts it', () async {
      await controller.sendText('سلام');
      api.sendError = null;
      expect(await controller.sendText('سلام'), isTrue);
      expect(api.sentKeys.toSet(), hasLength(1));

      expect(await controller.sendText('سلام'), isTrue);
      expect(api.sentKeys.toSet(), hasLength(2),
          reason: 'the same words after an answer are a new message');
    });

    test('gets a new key for other words or another reply', () async {
      await controller.sendText('سلام عليكم');
      controller.selectReplyTarget(const ChatReplyPreview(
          id: 'quoted', senderName: 'A', preview: 'p', deleted: false));
      await controller.sendText('سلام عليكم');
      expect(api.sentKeys.toSet(), hasLength(3));

      await controller.sendText('سلام عليكم');
      expect(api.sentKeys.toSet(), hasLength(3), reason: 'replies keep it too');
    });

    test('is over once the draft was emptied', () async {
      controller.draftEmptied();
      await controller.sendText('سلام');
      expect(api.sentKeys.toSet(), hasLength(2));
    });
  });
}

class _FakeDirectRealtimeClient
    implements ChatRealtimeClient, ChatRealtimePresenceClient {
  _FakeDirectRealtimeClient()
      : _events = StreamController<ChatRealtimeEvent>.broadcast(sync: true) {
    _events.onCancel = () => cancelled = true;
  }

  final directPeerIds = <String>[];
  final typingPeers = <String>[];
  final StreamController<ChatRealtimeEvent> _events;
  bool cancelled = false;

  void emit(ChatRealtimeEvent event) => _events.add(event);

  @override
  Stream<ChatRealtimeEvent> circleChatEvents(String circleId,
          {required String token, required String backendSessionId}) =>
      const Stream.empty();

  @override
  Stream<ChatRealtimeEvent> directChatEvents(String peerId,
      {required String token, required String backendSessionId}) {
    directPeerIds.add(peerId);
    return _events.stream;
  }

  @override
  Future<void> sendTyping(
      {String? circleId, String? dmPeerId, required bool isTyping}) async {
    if (isTyping && dmPeerId != null) typingPeers.add(dmPeerId);
  }

  @override
  Future<void> dispose() => _events.close();
}

class _FakeDirectApi extends ChatApiClient {
  _FakeDirectApi() : super(Dio());

  final pages = <ChatMessagePage>[];
  Future<ChatMessagePage>? nextPage;
  int listCalls = 0;
  int listFailuresLeft = 0;
  final sentPeerIds = <String>[];
  Object? openError;
  Object? sendError;
  final replyTargets = <String>[];
  final sentKeys = <String>[];
  final readIds = <String>[];
  Object? readFailure;

  @override
  Future<ChatMessage> sendDirectReplyMessage({
    required String token,
    required String sessionId,
    required String userId,
    required String content,
    required String replyToId,
    required String idempotencyKey,
  }) async {
    sentKeys.add(idempotencyKey);
    if (sendError != null) throw sendError!;
    sentPeerIds.add(userId);
    replyTargets.add(replyToId);
    return _directMessage('server-reply');
  }

  @override
  Future<void> markDirectMessagesRead({
    required String token,
    required String sessionId,
    required String userId,
    required List<String> messageIds,
    required String idempotencyKey,
  }) async {
    if (readFailure case final failure?) throw failure;
    readIds.addAll(messageIds);
  }

  @override
  Future<ChatMessagePage> listDirectMessages({
    required String token,
    required String sessionId,
    required String userId,
    int? limit,
    String? before,
  }) async {
    listCalls++;
    if (openError != null) throw openError!;
    if (listFailuresLeft > 0) {
      listFailuresLeft--;
      throw StateError('socket reset');
    }
    if (nextPage case final page?) {
      nextPage = null;
      return page;
    }
    return pages.removeAt(0);
  }

  @override
  Future<ChatMessage> sendDirectTextMessage({
    required String token,
    required String sessionId,
    required String userId,
    required String content,
    required String idempotencyKey,
  }) async {
    sentKeys.add(idempotencyKey);
    if (sendError != null) throw sendError!;
    sentPeerIds.add(userId);
    return _directMessage('server-message');
  }
}
