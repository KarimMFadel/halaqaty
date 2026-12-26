import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/chat/application/group_chat_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_presence_controller.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_api_client.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_realtime_client.dart';
import 'package:halaqaty_mobile/features/chat/data/pending_message_store.dart';

const _circleId = '22222222-2222-2222-2222-222222222222';
const _senderId = '33333333-3333-3333-3333-333333333333';

ChatMessage _message(
  String id, {
  DateTime? sentAt,
  ChatDeliveryStatus status = ChatDeliveryStatus.delivered,
  String content = 'نص',
  String senderId = _senderId,
}) =>
    ChatMessage(
      id: id,
      senderId: senderId,
      circleId: _circleId,
      content: content,
      type: ChatMessageType.text,
      sentAt: sentAt ?? DateTime.utc(2026, 9, 3, 12),
      deliveryStatus: status,
    );

ChatMessagePage _page(
  List<ChatMessage> messages, {
  bool hasMore = false,
  String? nextBefore,
}) =>
    ChatMessagePage(
        messages: messages, hasMore: hasMore, nextBefore: nextBefore);

void main() {
  test('initial history marks only eligible incoming messages as read',
      () async {
    final api = _FakeChatApi()
      ..pages.add(_page([
        _message('incoming', senderId: 'other'),
        _message('own', senderId: 'user'),
      ]));
    final presence = ChatPresenceController(
      api,
      () async => (token: 'token', sessionId: 'session', userId: 'user'),
    );
    final controller = GroupChatController(
      api,
      () async => (token: 'token', sessionId: 'session', userId: 'user'),
      realtime: _FakeChatRealtimeClient(),
      presence: presence,
    );
    addTearDown(() {
      controller.dispose();
      presence.dispose();
    });

    await controller.open('circle');

    expect(api.groupReadIds, ['incoming']);
  });

  group('read marks', () {
    late _FakeChatApi api;
    late _FakeChatRealtimeClient realtime;
    late ChatPresenceController presence;
    late GroupChatController controller;

    setUp(() {
      api = _FakeChatApi();
      realtime = _FakeChatRealtimeClient();
      presence = ChatPresenceController(
        api,
        () async => (token: 'token', sessionId: 'session', userId: 'user'),
      );
      controller = GroupChatController(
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

    test('a hidden chat reads nothing on a reconnect until it shows', () async {
      api
        ..pages.add(_page([]))
        ..pages.add(_page([_message('missed', senderId: 'other')]));
      controller.setVisible(false);
      await controller.open(_circleId);

      realtime.emit(const ChatReconnectedEvent(eventId: 'reconnected'));
      await pumpEventQueue();
      expect(controller.state.messages, hasLength(1));
      expect(api.groupReadIds, isEmpty);

      controller.setVisible(true);
      await pumpEventQueue();
      expect(api.groupReadIds, ['missed']);
    });

    test('an archived circle sends no marks, which the server refuses',
        () async {
      final page = _page([_message('old', senderId: 'other')]);
      api.pages.addAll([page, page]);
      controller.setReadOnly(true);
      await controller.open(_circleId);

      realtime.emit(const ChatReconnectedEvent(eventId: 'reconnected'));
      await pumpEventQueue();

      expect(api.listCalls, hasLength(2));
      expect(api.groupReadIds, isEmpty);
    });

    test('a late failure of an earlier opening does not touch the new one',
        () async {
      final early = Completer<ChatMessagePage>();
      final late = Completer<ChatMessagePage>();
      api.nextListResult = early.future;
      final first = controller.open(_circleId);
      await pumpEventQueue();
      api.nextListResult = late.future;
      final second = controller.open(_circleId);
      await pumpEventQueue();

      early.completeError(const ChatApiException(
          statusCode: 500, code: 'internal', message: 'failed'));
      await first;
      expect(controller.state.status, GroupChatStatus.loading);

      late.completeError(const ChatApiException(
          statusCode: 500, code: 'internal', message: 'failed'));
      await second;
      expect(controller.state.status, GroupChatStatus.error);
    });

    test('a reconnect during the first load never leaves the chat loading',
        () async {
      final firstPage = Completer<ChatMessagePage>();
      api.nextListResult = firstPage.future;
      final opening = controller.open(_circleId);
      await pumpEventQueue();

      api.listFailuresLeft = 3;
      realtime.emit(const ChatReconnectedEvent(eventId: 'reconnected'));
      await pumpEventQueue();
      firstPage.complete(_page([_message('loaded', senderId: 'other')]));
      await opening;

      expect(controller.state.status, GroupChatStatus.ready);
      expect(controller.state.messages.single.id, 'loaded');
    });

    test('catching up after a reconnect is tried again when it fails',
        () async {
      api.pages.add(_page([_message('mine', senderId: 'user')]));
      await controller.open(_circleId);
      api
        ..listFailuresLeft = 2
        ..pages.add(_page([
          _message('mine', senderId: 'user', status: ChatDeliveryStatus.read)
        ]));

      realtime.emit(const ChatReconnectedEvent(eventId: 'reconnected'));
      await pumpEventQueue();

      expect(controller.state.messages.single.deliveryStatus,
          ChatDeliveryStatus.read);
      expect(api.listCalls, hasLength(4));
    });

    test('a read event updates the mark of that message without a reload',
        () async {
      api.pages.add(_page([
        _message('read', senderId: 'user'),
        _message('unread', senderId: 'user'),
      ]));
      await controller.open(_circleId);

      realtime.emit(ChatMessageReadEvent(
        eventId: 'read-1',
        messageIds: ['read'],
        readerId: 'other',
        readAt: DateTime.utc(2026, 9, 3, 13),
      ));
      await pumpEventQueue();

      final readers = {
        for (final message in controller.state.messages)
          message.id: presence
              .readReceiptsFor(message)
              .map((receipt) => receipt.readerId)
              .toList()
      };
      expect(readers, {
        'read': ['other'],
        'unread': isEmpty,
      });
      expect(api.listCalls, hasLength(1));
    });

    test('a failed mark hides neither the chat nor its older messages',
        () async {
      api
        ..readFailure = const ChatApiException(
            statusCode: 403, code: 'forbidden', message: 'forbidden')
        ..pages.add(_page([_message('new', senderId: 'other')],
            hasMore: true, nextBefore: 'cursor'))
        ..pages.add(_page([
          _message('old',
              senderId: 'other', sentAt: DateTime.utc(2026, 9, 3, 11))
        ]));

      await controller.open(_circleId);
      await controller.loadOlder();

      expect(controller.state.status, GroupChatStatus.ready);
      expect(controller.state.actionErrorMessage, isNull);
      expect(controller.state.messages.map((m) => m.id), ['new', 'old']);
    });

    test('a reconnect shows what was read meanwhile and reads what arrived',
        () async {
      api
        ..pages.add(_page([_message('mine', senderId: 'user')]))
        ..pages.add(_page([
          _message('missed',
              senderId: 'other', sentAt: DateTime.utc(2026, 9, 3, 13)),
          _message('mine', senderId: 'user', status: ChatDeliveryStatus.read),
        ]));
      await controller.open(_circleId);

      realtime.emit(const ChatReconnectedEvent(eventId: 'reconnected'));
      await pumpEventQueue();

      expect(controller.state.messages.last.deliveryStatus,
          ChatDeliveryStatus.read);
      expect(api.groupReadIds, ['missed']);
    });
  });

  group('F-020 T037: a chat hidden behind another room view', () {
    late _FakeChatApi api;
    late _FakeChatRealtimeClient realtime;
    late GroupChatController controller;

    setUp(() async {
      api = _FakeChatApi()
        ..pages.add(_page([_message('old', senderId: 'other')]));
      realtime = _FakeChatRealtimeClient();
      final presence = ChatPresenceController(
        api,
        () async => (token: 'token', sessionId: 'session', userId: 'user'),
      );
      controller = GroupChatController(
        api,
        () async => (token: 'token', sessionId: 'session', userId: 'user'),
        realtime: realtime,
        presence: presence,
        pendingStore: _MemoryDrafts(),
      )..setVisible(false);
      addTearDown(() {
        controller.dispose();
        presence.dispose();
      });
      await controller.open(_circleId);
    });

    Future<void> receive(String id, {String senderId = 'other'}) async {
      realtime.emit(ChatMessageEvent(
          eventId: 'event-$id', message: _message(id, senderId: senderId)));
      await pumpEventQueue();
    }

    test('loading the history reads nothing', () {
      expect(api.groupReadIds, isEmpty);
      expect(controller.state.hasUnseen, isFalse,
          reason: 'old messages are not new');
    });

    test('a new message raises the sign without being read', () async {
      await receive('new');

      expect(controller.state.hasUnseen, isTrue);
      expect(api.groupReadIds, isEmpty);
    });

    Future<void> reconnectTo(List<ChatMessage> messages) async {
      api.pages.add(_page(messages));
      realtime.emit(const ChatReconnectedEvent(eventId: 'reconnected'));
      await pumpEventQueue();
    }

    final later = DateTime.utc(2026, 9, 3, 13);
    final earlier = DateTime.utc(2026, 9, 3, 11);

    test('a message missed while disconnected raises the sign, unread',
        () async {
      await reconnectTo([
        _message('missed', senderId: 'other', sentAt: later),
        _message('old', senderId: 'other'),
      ]);

      expect(controller.state.messages, hasLength(2));
      expect(controller.state.hasUnseen, isTrue);
      expect(api.groupReadIds, isEmpty);

      controller.setVisible(true);
      await pumpEventQueue();
      expect(controller.state.hasUnseen, isFalse);
      expect(api.groupReadIds, unorderedEquals(['old', 'missed']));
    });

    test(
        'the first message of an empty chat raises the sign, also next to '
        'their own unsent one', () async {
      api.pages.add(_page([]));
      await controller.open(_circleId);
      // Keeps the time of this phone, later than the missed message.
      api.sendFailure = StateError('offline');
      await controller.sendText('unsent');
      expect(controller.state.messages.single.sentAt.isAfter(later), isTrue);

      await reconnectTo([_message('missed', senderId: 'other')]);

      expect(controller.state.messages, hasLength(2));
      expect(controller.state.hasUnseen, isTrue);
    });

    test('a reconnect that brings nothing new raises nothing', () async {
      await reconnectTo([
        _message('mine', senderId: 'user', sentAt: later),
        _message('old', senderId: 'other'),
        // Fills the page after another message was deleted.
        _message('older', senderId: 'other', sentAt: earlier),
      ]);

      expect(controller.state.messages, hasLength(3));
      expect(controller.state.hasUnseen, isFalse);
    });

    test('a message missed while the chat shows raises nothing', () async {
      controller.setVisible(true);
      await reconnectTo([
        _message('missed', senderId: 'other', sentAt: later),
        _message('old', senderId: 'other'),
      ]);

      expect(controller.state.messages, hasLength(2));
      expect(controller.state.hasUnseen, isFalse);
    });

    test('their own message, or the same one twice, raises nothing', () async {
      await receive('mine', senderId: 'user');
      expect(controller.state.hasUnseen, isFalse);

      controller.setVisible(true);
      await receive('seen');
      controller.setVisible(false);
      await receive('seen');
      expect(controller.state.hasUnseen, isFalse);
    });

    test('showing the chat reads what it holds, once, and clears the sign',
        () async {
      await receive('new');
      controller.setVisible(true);
      await pumpEventQueue();

      expect(controller.state.hasUnseen, isFalse);
      expect(api.groupReadIds, unorderedEquals(['old', 'new']));

      controller
        ..setVisible(false)
        ..setVisible(true);
      await pumpEventQueue();
      expect(api.groupReadIds, hasLength(2));
    });

    test('F-020: a room closing without showing its chat reads nothing',
        () async {
      await receive('new');
      controller.setVisible(true, readHeld: false);
      await pumpEventQueue();

      expect(api.groupReadIds, isEmpty);
      expect(controller.state.hasUnseen, isFalse);
      await receive('live');
      expect(api.groupReadIds, ['live'],
          reason: 'a chat shown afterwards reads as usual');
    });

    test('while shown, a new message is read at once', () async {
      controller.setVisible(true);
      await receive('live');

      expect(api.groupReadIds, contains('live'));
      expect(controller.state.hasUnseen, isFalse);
    });
  });

  test('open loads the authoritative newest-first page and subscribes',
      () async {
    final api = _FakeChatApi()
      ..pages.add(_page(
        [
          _message('m2', sentAt: DateTime.utc(2026, 9, 3, 12, 5)),
          _message('m1')
        ],
        hasMore: true,
        nextBefore: 'cursor-1',
      ));
    final realtime = _FakeChatRealtimeClient();
    final controller = _controller(api, realtime);
    addTearDown(controller.dispose);

    await controller.open(_circleId);

    expect(controller.state.status, GroupChatStatus.ready);
    expect(controller.state.messages.map((m) => m.id), ['m2', 'm1']);
    expect(controller.state.hasMore, isTrue);
    expect(controller.state.nextBefore, 'cursor-1');
    expect(realtime.circleChatEventsCalls, 1);
  });

  test('loadOlder pages with the before cursor and prepends older messages',
      () async {
    final api = _FakeChatApi()
      ..pages.add(_page(
        [
          _message('m2', sentAt: DateTime.utc(2026, 9, 3, 12, 5)),
          _message('m1')
        ],
        hasMore: true,
        nextBefore: 'cursor-1',
      ))
      ..pages
          .add(_page([_message('m0', sentAt: DateTime.utc(2026, 9, 3, 11))]));
    final controller = _controller(api, _FakeChatRealtimeClient());
    addTearDown(controller.dispose);
    await controller.open(_circleId);

    await controller.loadOlder();

    expect(
        api.listCalls.singleWhere((c) => c.before != null).before, 'cursor-1');
    expect(controller.state.messages.map((m) => m.id), ['m2', 'm1', 'm0']);
    expect(controller.state.hasMore, isFalse);

    await controller.loadOlder();
    expect(api.listCalls, hasLength(2));
  });

  test('loadOlder marks newly loaded eligible incoming messages as read',
      () async {
    final api = _FakeChatApi()
      ..pages.add(_page([_message('own', senderId: _senderId)],
          hasMore: true, nextBefore: 'cursor-1'))
      ..pages.add(_page([
        _message('incoming', senderId: 'other'),
        _message('older-own', senderId: _senderId),
      ]));
    final presence = ChatPresenceController(
      api,
      () async => (token: 'token', sessionId: 'session', userId: _senderId),
    );
    final controller = GroupChatController(
      api,
      () async => (token: 'token', sessionId: 'session', userId: _senderId),
      realtime: _FakeChatRealtimeClient(),
      presence: presence,
    );
    addTearDown(() {
      controller.dispose();
      presence.dispose();
    });

    await controller.open(_circleId);
    await controller.loadOlder();

    expect(api.groupReadIds, ['incoming']);
  });

  test('projects deletion events as an idempotent redaction', () async {
    final realtime = _FakeChatRealtimeClient();
    final controller = _controller(
      _FakeChatApi()
        ..pages.add(_page([
          _message('deleted', content: 'private', senderId: 'other').copyWith(
            mediaUrl: 'https://media.example/private',
            pinnedAt: DateTime.utc(2026, 9, 3, 12),
            replyPreview: const ChatReplyPreviewProjection(
              id: 'reply',
              senderName: 'other',
              preview: 'quoted private text',
              deleted: false,
            ),
          ),
        ])),
      realtime,
    );
    addTearDown(controller.dispose);

    await controller.open(_circleId);
    final event = ChatMessageDeletedEvent(
      eventId: 'group-deleted-event',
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

  test('sendText is optimistic pending then replaces with the server message',
      () async {
    final api = _FakeChatApi()..pages.add(_page([_message('m1')]));
    final sendCompleter = Completer<ChatMessage>();
    api.nextSendResult = sendCompleter.future;
    final controller = _controller(api, _FakeChatRealtimeClient());
    addTearDown(controller.dispose);
    await controller.open(_circleId);

    final sending = controller.sendText('مرحبا');
    await Future<void>.delayed(Duration.zero);
    final inFlight =
        controller.state.messages.singleWhere((m) => m.content == 'مرحبا');
    // The request has left the local queue but acceptance is unconfirmed:
    // the local projection shows `sent` (US5-AC2), never a server state.
    expect(inFlight.deliveryStatus, ChatDeliveryStatus.sent);
    expect(inFlight.senderId, _senderId);

    final serverMessage = _message('server-1',
        status: ChatDeliveryStatus.delivered, content: 'مرحبا');
    sendCompleter.complete(serverMessage);
    expect(await sending, isTrue);

    expect(
        controller.state.messages
            .where((m) => m.content == 'مرحبا')
            .map((m) => m.id),
        ['server-1']);
    final replaced =
        controller.state.messages.singleWhere((m) => m.id == 'server-1');
    expect(replaced.deliveryStatus, ChatDeliveryStatus.delivered);
    expect(api.sentIdempotencyKeys, hasLength(1));
    expect(api.sentContents, ['مرحبا']);
  });

  test('duplicate realtime messages are deduplicated by message id', () async {
    final api = _FakeChatApi()..pages.add(_page([_message('m1')]));
    final realtime = _FakeChatRealtimeClient();
    final controller = _controller(api, realtime);
    addTearDown(controller.dispose);
    await controller.open(_circleId);

    final message = _message('m3', sentAt: DateTime.utc(2026, 9, 3, 12, 10));
    // Distinct event ids prove dedup happens at the message-id level.
    realtime.emit(ChatMessageEvent(eventId: 'event-1', message: message));
    realtime.emit(ChatMessageEvent(eventId: 'event-2', message: message));

    expect(controller.state.messages.where((m) => m.id == 'm3'), hasLength(1));
    expect(controller.state.messages.map((m) => m.id), ['m3', 'm1']);
  });

  test('T099: a live message borrows the name history already gave its sender',
      () async {
    final named = ChatMessage(
      id: 'm1',
      senderId: _senderId,
      circleId: _circleId,
      content: 'نص',
      type: ChatMessageType.text,
      sentAt: DateTime.utc(2026, 9, 3, 12),
      deliveryStatus: ChatDeliveryStatus.delivered,
      senderName: 'فاطمة',
    );
    final api = _FakeChatApi()..pages.add(_page([named]));
    final realtime = _FakeChatRealtimeClient();
    final controller = _controller(api, realtime);
    addTearDown(controller.dispose);
    await controller.open(_circleId);

    // Live events carry no name (ws_events.md, SR-006).
    realtime.emit(ChatMessageEvent(
        eventId: 'event-1',
        message: _message('m2', sentAt: DateTime.utc(2026, 9, 3, 12, 5))));
    realtime.emit(ChatMessageEvent(
        eventId: 'event-2',
        message: _message('m3',
            sentAt: DateTime.utc(2026, 9, 3, 12, 6), senderId: 'stranger')));

    final byId = {for (final m in controller.state.messages) m.id: m};
    expect(byId['m2']!.senderName, 'فاطمة');
    expect(byId['m3']!.senderName, isNull);
  });

  test('unknown events reconcile against authoritative history', () async {
    final api = _FakeChatApi()
      ..pages.add(_page([_message('m1')]))
      ..pages.add(_page([
        _message('m2', sentAt: DateTime.utc(2026, 9, 3, 12, 5)),
        _message('m1'),
      ]));
    final realtime = _FakeChatRealtimeClient();
    final controller = _controller(api, realtime);
    addTearDown(controller.dispose);
    await controller.open(_circleId);

    realtime
        .emit(const ChatUnknownEvent(eventId: 'event-9', type: 'chat.typing'));
    await Future<void>.delayed(Duration.zero);

    expect(api.listCalls, hasLength(2));
    expect(api.listCalls.last.before, isNull);
    expect(controller.state.messages.map((m) => m.id), ['m2', 'm1']);
  });

  test('a realtime message arriving during the initial page load survives',
      () async {
    // The REST snapshot is in flight while a commit is delivered live: the
    // page predates the commit, so applying it must merge, not replace
    // (FR-011 REST/realtime arrival in either order).
    final listGate = Completer<ChatMessagePage>();
    final api = _FakeChatApi()..nextListResult = listGate.future;
    final realtime = _FakeChatRealtimeClient();
    final controller = _controller(api, realtime);
    addTearDown(controller.dispose);

    final opening = controller.open(_circleId);
    await Future<void>.delayed(Duration.zero);
    realtime.emit(ChatMessageEvent(
      eventId: 'event-live',
      message: _message('m-live', sentAt: DateTime.utc(2026, 9, 3, 12, 30)),
    ));
    listGate.complete(_page([_message('m1')]));
    await opening;

    expect(controller.state.messages.map((m) => m.id), ['m-live', 'm1']);
  });

  test('close stops realtime updates and resets the projection', () async {
    final api = _FakeChatApi()..pages.add(_page([_message('m1')]));
    final realtime = _FakeChatRealtimeClient();
    final controller = _controller(api, realtime);
    addTearDown(controller.dispose);
    await controller.open(_circleId);

    await controller.close();
    realtime.emit(ChatMessageEvent(
      eventId: 'event-late',
      message: _message('m3', sentAt: DateTime.utc(2026, 9, 3, 12, 10)),
    ));

    expect(controller.state.status, GroupChatStatus.idle);
    expect(controller.state.messages, isEmpty);
  });

  test('open failure surfaces an error state', () async {
    final api = _FakeChatApi()..listFailure = StateError('history failed');
    final controller = _controller(api, _FakeChatRealtimeClient());
    addTearDown(controller.dispose);

    await controller.open(_circleId);

    expect(controller.state.status, GroupChatStatus.error);
    expect(controller.state.errorMessage, contains('history failed'));
  });

  test('send failure surfaces an action error and drops the optimistic item',
      () async {
    final api = _FakeChatApi()
      ..pages.add(_page([_message('m1')]))
      ..sendFailure = StateError('send failed');
    final controller = _controller(api, _FakeChatRealtimeClient());
    addTearDown(controller.dispose);
    await controller.open(_circleId);

    // The draft survives rejection so the composer can retry: false means
    // the server did not accept the message.
    expect(await controller.sendText('مرحبا'), isFalse);

    expect(controller.state.status, GroupChatStatus.ready);
    expect(controller.state.actionErrorMessage, contains('send failed'));
    expect(controller.state.messages.map((m) => m.id), ['m1']);
  });

  test('sendText returns false on invalid drafts and failed credentials',
      () async {
    var credentialsFail = false;
    final api = _FakeChatApi()..pages.add(_page([_message('m1')]));
    final controller = GroupChatController(
      api,
      () async {
        if (credentialsFail) throw StateError('token expired');
        return (token: 'token', sessionId: 'session', userId: _senderId);
      },
      realtime: _FakeChatRealtimeClient(),
    );
    addTearDown(controller.dispose);
    await controller.open(_circleId);

    // Invalid (whitespace-only) draft: rejected before any REST call.
    expect(await controller.sendText('   '), isFalse);
    expect(api.sentContents, isEmpty);

    // Credential failure: rejected and surfaced as an action error.
    credentialsFail = true;
    expect(await controller.sendText('مرحبا'), isFalse);
    expect(api.sentContents, isEmpty);
    expect(controller.state.actionErrorMessage, contains('token expired'));
  });
}

GroupChatController _controller(
        _FakeChatApi api, _FakeChatRealtimeClient realtime) =>
    GroupChatController(
      api,
      () async => (token: 'token', sessionId: 'session', userId: _senderId),
      realtime: realtime,
    );

class _ListCall {
  const _ListCall({this.before});
  final String? before;
}

class _MemoryDrafts extends Fake implements PendingMessageStore {
  final _drafts = <String, PendingMessageEnvelope>{};

  @override
  Future<List<PendingMessageEnvelope>> loadAll() async => [..._drafts.values];

  @override
  Future<void> save(PendingMessageEnvelope envelope) async =>
      _drafts[envelope.idempotencyKey] = envelope;

  @override
  Future<void> discard(String idempotencyKey) async =>
      _drafts.remove(idempotencyKey);
}

class _FakeChatApi extends ChatApiClient {
  _FakeChatApi() : super(Dio());

  final pages = <ChatMessagePage>[];
  final listCalls = <_ListCall>[];
  Object? listFailure;
  int listFailuresLeft = 0;
  Future<ChatMessagePage>? nextListResult;

  final sentIdempotencyKeys = <String>[];
  final sentContents = <String>[];
  Future<ChatMessage>? nextSendResult;
  Object? sendFailure;
  final groupReadIds = <String>[];
  Object? readFailure;

  @override
  Future<void> markMessagesRead({
    required String token,
    required String sessionId,
    required String circleId,
    required List<String> messageIds,
    required String idempotencyKey,
    String? replyToId,
  }) async {
    if (readFailure case final failure?) throw failure;
    groupReadIds.addAll(messageIds);
  }

  @override
  Future<ChatMessagePage> listMessages({
    required String token,
    required String sessionId,
    required String circleId,
    int? limit,
    String? before,
  }) async {
    listCalls.add(_ListCall(before: before));
    if (listFailure != null) throw listFailure!;
    if (listFailuresLeft > 0) {
      listFailuresLeft--;
      throw StateError('socket reset');
    }
    if (nextListResult != null) return nextListResult!;
    if (pages.isEmpty) {
      throw StateError('No canned page for list call');
    }
    return pages.removeAt(0);
  }

  @override
  Future<ChatMessage> sendTextMessage({
    required String token,
    required String sessionId,
    required String circleId,
    required String content,
    required String idempotencyKey,
    String? replyToId,
  }) async {
    sentIdempotencyKeys.add(idempotencyKey);
    sentContents.add(content);
    if (sendFailure != null) throw sendFailure!;
    return nextSendResult!;
  }
}

class _FakeChatRealtimeClient implements ChatRealtimeClient {
  final StreamController<ChatRealtimeEvent> _events =
      StreamController<ChatRealtimeEvent>.broadcast(sync: true);

  int circleChatEventsCalls = 0;

  void emit(ChatRealtimeEvent event) => _events.add(event);

  @override
  Stream<ChatRealtimeEvent> circleChatEvents(
    String circleId, {
    required String token,
    required String backendSessionId,
  }) {
    circleChatEventsCalls++;
    return _events.stream;
  }

  @override
  Future<void> dispose() => _events.close();
}
