import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/chat/application/group_chat_controller.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_api_client.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_realtime_client.dart';
import 'package:halaqaty_mobile/features/chat/data/pending_message_store.dart';

void main() {
  test('disposing during credential lookup prevents a send', () async {
    final lookup =
        Completer<({String token, String sessionId, String userId})>();
    var delaying = false;
    final api = _DeliveryApi(failuresBeforeSuccess: 0);
    final controller = GroupChatController(
      api,
      () => delaying ? lookup.future : _credentials(),
      realtime: _Realtime(),
    );
    await controller.open('circle');
    delaying = true;
    final sending = controller.sendText('private');
    controller.dispose();
    lookup.completeError(StateError('signed out'));
    expect(await sending, isFalse);
    expect(api.keys, isEmpty);
  });

  test('disposing during retry delay prevents another send', () async {
    final delay = Completer<void>();
    final api = _DeliveryApi(failuresBeforeSuccess: 99);
    final controller = GroupChatController(
      api,
      _credentials,
      realtime: _Realtime(),
      pendingStore: PendingMessageStore(_MemoryStorage(), userId: 'user'),
      retryDelay: (_) => delay.future,
    );
    await controller.open('circle');
    await controller.sendText('private');
    controller.dispose();
    delay.complete();
    await Future<void>.delayed(Duration.zero);
    expect(api.keys, hasLength(1));
  });

  test('retry schedule is exactly 1, 2, then 4 seconds', () {
    expect(chatRetryDelays, const [
      Duration(seconds: 1),
      Duration(seconds: 2),
      Duration(seconds: 4),
    ]);
  });

  test(
    'failed send retries 1/2/4 then exposes editable terminal state',
    () async {
      final delays = <Duration>[];
      final store = PendingMessageStore(_MemoryStorage(), userId: 'user');
      final api = _DeliveryApi(failuresBeforeSuccess: 99);
      final controller = GroupChatController(
        api,
        _credentials,
        realtime: _Realtime(),
        pendingStore: store,
        retryDelay: (delay) async => delays.add(delay),
      );
      await controller.open('circle');
      expect(await controller.sendText('draft'), isTrue);
      await _until(() => controller.state.terminalFailures.isNotEmpty);

      final key = controller.state.terminalFailures.keys.single;
      expect(delays, chatRetryDelays);
      expect(api.keys, everyElement(key));
      // Editing a terminal draft rotates the idempotency key: the spec rejects
      // reusing one key for materially different content.
      await controller.editPending(key, 'edited');
      final edited = (await store.loadAll()).single;
      expect(edited.content, 'edited');
      expect(edited.idempotencyKey, isNot(key));
      // The server still fails, so the edited draft fails under its own key.
      expect(controller.state.terminalFailures.keys, [edited.idempotencyKey]);
      await controller.discardPending(edited.idempotencyKey);
      expect(await store.loadAll(), isEmpty);
    },
  );

  test(
    'a 429 with Retry-After replaces the next delay, capped at 30s',
    () async {
      final delays = <Duration>[];
      final api = _DeliveryApi(failuresBeforeSuccess: 2)..rateLimited = true;
      final controller = GroupChatController(
        api,
        _credentials,
        realtime: _Realtime(),
        pendingStore: PendingMessageStore(_MemoryStorage(), userId: 'user'),
        retryDelay: (delay) async => delays.add(delay),
      );
      await controller.open('circle');
      expect(await controller.sendText('draft'), isTrue);
      await _until(() => api.keys.length == 3);

      // Schedule [1, 2, 4]: every failed attempt was a 429 carrying
      // Retry-After 60s, so each following wait honors the server but is
      // capped at 30 seconds (FR-008).
      expect(delays, const [Duration(seconds: 30), Duration(seconds: 30)]);
      expect(api.keys.toSet(), hasLength(1));
    },
  );

  test(
    'restored pending messages keep the sender id after a restart',
    () async {
      final storage = _MemoryStorage();
      final first = GroupChatController(
        _DeliveryApi(failuresBeforeSuccess: 99),
        _credentials,
        realtime: _Realtime(),
        pendingStore: PendingMessageStore(storage, userId: 'user'),
        retryDelay: (delay) async {},
      );
      await first.open('circle');
      await first.sendText('offline draft');
      await _until(() => first.state.terminalFailures.isNotEmpty);

      // New controller, same durable storage: the restarted app restores the
      // queued draft as the user's OWN pending message (FR-008/US2-AC1).
      final restored = GroupChatController(
        _DeliveryApi(failuresBeforeSuccess: 99),
        _credentials,
        realtime: _Realtime(),
        pendingStore: PendingMessageStore(storage, userId: 'user'),
        retryDelay: (delay) async {},
      );
      await restored.open('circle');
      await _until(() => restored.state.messages.isNotEmpty);
      final pending = restored.state.messages.singleWhere(
        (m) => m.content == 'offline draft',
      );
      expect(pending.senderId, 'user');
      expect(pending.deliveryStatus, ChatDeliveryStatus.pending);
    },
  );

  test(
    'a draft written by another account is never restored or sent',
    () async {
      final storage = _MemoryStorage();
      await PendingMessageStore(storage, userId: 'user-a').save(
        const PendingMessageEnvelope(
          idempotencyKey: 'draft-a',
          circleId: 'circle',
          content: 'from A',
        ),
      );
      final api = _DeliveryApi(failuresBeforeSuccess: 0);
      final controller = GroupChatController(
        api,
        () async => (token: 'token', sessionId: 'session', userId: 'user-b'),
        realtime: _Realtime(),
        pendingStore: PendingMessageStore(storage, userId: 'user-b'),
        retryDelay: (delay) async {},
      );

      await controller.open('circle');
      await Future<void>.delayed(Duration.zero);

      expect(controller.state.messages, isEmpty);
      expect(api.keys, isEmpty);
    },
  );

  test('editing a terminal draft issues a fresh idempotency key', () async {
    final store = PendingMessageStore(_MemoryStorage(), userId: 'user');
    final api = _DeliveryApi(failuresBeforeSuccess: 99);
    final controller = GroupChatController(
      api,
      _credentials,
      realtime: _Realtime(),
      pendingStore: store,
      retryDelay: (delay) async {},
    );
    await controller.open('circle');
    await controller.sendText('original');
    await _until(() => controller.state.terminalFailures.isNotEmpty);
    final oldKey = controller.state.terminalFailures.keys.single;

    await controller.editPending(oldKey, 'materially different');

    final envelope = (await store.loadAll()).single;
    expect(envelope.idempotencyKey, isNot(oldKey));
    expect(envelope.content, 'materially different');
    expect(controller.state.messages.map((m) => m.id), [
      envelope.idempotencyKey,
    ]);
    expect(controller.state.terminalFailures.keys, [envelope.idempotencyKey]);
  });

  test('an in-flight optimistic message shows the sent state', () async {
    final api = _DeliveryApi(failuresBeforeSuccess: 0);
    final sendGate = Completer<ChatMessage>();
    api.nextResult = sendGate.future;
    final controller = GroupChatController(
      api,
      _credentials,
      realtime: _Realtime(),
      pendingStore: PendingMessageStore(_MemoryStorage(), userId: 'user'),
    );
    await controller.open('circle');

    final sending = controller.sendText('in flight');
    await Future<void>.delayed(Duration.zero);
    final optimistic = controller.state.messages.singleWhere(
      (m) => m.content == 'in flight',
    );
    expect(optimistic.deliveryStatus, ChatDeliveryStatus.sent);

    sendGate.complete(
      ChatMessage(
        id: 'server',
        senderId: 'user',
        circleId: 'circle',
        content: 'in flight',
        type: ChatMessageType.text,
        sentAt: DateTime.utc(2026),
        deliveryStatus: ChatDeliveryStatus.delivered,
      ),
    );
    expect(await sending, isTrue);
    expect(controller.state.messages.single.id, 'server');
  });

  test('a message queued before the credentials failed is sent once', () async {
    var lookups = 0;
    final api = _DeliveryApi(failuresBeforeSuccess: 0);
    final controller = GroupChatController(
      api,
      // Opening looks twice, sending once before and once after the queue.
      () => ++lookups == 4
          ? throw StateError('token refresh failed')
          : _credentials(),
      realtime: _Realtime(),
      pendingStore: PendingMessageStore(_MemoryStorage(), userId: 'user'),
      retryDelay: (_) async {},
    );
    addTearDown(controller.dispose);
    await controller.open('circle');

    expect(await controller.sendText('draft'), isTrue);
    expect(lookups, 4);
    await _until(() => controller.state.messages.single.id == 'server');
    expect(api.keys, hasLength(1));
    expect(controller.state.actionErrorMessage, isNull);
  });

  test('without a pending queue a failed message is not kept', () async {
    final api = _DeliveryApi(failuresBeforeSuccess: 99);
    final controller = GroupChatController(
      api,
      _credentials,
      realtime: _Realtime(),
      retryDelay: (_) async {},
    );
    addTearDown(controller.dispose);
    await controller.open('circle');

    expect(await controller.sendText('draft'), isFalse);
    await Future<void>.delayed(Duration.zero);
    expect(api.keys, hasLength(1));
    expect(controller.state.messages, isEmpty);
  });

  group('a message that ran out of retries', () {
    late PendingMessageStore store;
    late GroupChatController controller;
    late String key;
    Completer<void>? delay;

    Future<_DeliveryApi> fail({int failuresBeforeSuccess = 4}) async {
      delay = null;
      store = PendingMessageStore(_MemoryStorage(), userId: 'user');
      final api = _DeliveryApi(failuresBeforeSuccess: failuresBeforeSuccess);
      controller = GroupChatController(
        api,
        _credentials,
        realtime: _Realtime(),
        pendingStore: store,
        retryDelay: (_) async => delay?.future,
      );
      addTearDown(controller.dispose);
      await controller.open('circle');
      await controller.sendText('draft');
      await _until(() => controller.state.terminalFailures.isNotEmpty);
      key = controller.state.terminalFailures.keys.single;
      return api;
    }

    test('is sent once more with its own key when saved unchanged', () async {
      final api = await fail();
      await controller.editPending(key, 'draft ');

      expect(api.keys, List.filled(5, key));
      expect(controller.state.messages.single.id, 'server');
      expect(await store.loadAll(), isEmpty);
    });

    test('is sent right away with a new key when changed', () async {
      final api = await fail();
      await controller.editPending(key, 'changed');

      expect(api.keys, hasLength(5));
      expect(api.keys.last, isNot(key));
      expect(controller.state.messages.single.content, 'changed');
      expect(await store.loadAll(), isEmpty);
    });

    test('is not sent after it is discarded during a retry', () async {
      final api = await fail();
      delay = Completer<void>();
      final retrying = controller.retryPending(idempotencyKey: key);
      await controller.discardPending(key);
      delay!.complete();
      await retrying;

      expect(api.keys, hasLength(4));
      expect(controller.state.messages, isEmpty);
      expect(controller.state.terminalFailures, isEmpty);
    });

    test('still shows its failure after older messages load', () async {
      final api = await fail(failuresBeforeSuccess: 99);
      api.hasMore = true;
      controller.handleRealtimeEvent(
          const ChatUnknownEvent(eventId: 'e', type: 'unknown'));
      await _until(() => controller.state.hasMore);
      await controller.loadOlder();

      expect(controller.state.terminalFailures.keys, [key]);
    });
  });

  group('a chat reopened during a retry sends the message again', () {
    late List<Completer<void>> delays;
    late _DeliveryApi api;
    late GroupChatController controller;

    setUp(() async {
      delays = [];
      api = _DeliveryApi(failuresBeforeSuccess: 1);
      controller = GroupChatController(
        api,
        _credentials,
        realtime: _Realtime(),
        pendingStore: PendingMessageStore(_MemoryStorage(), userId: 'user'),
        retryDelay: (_) {
          delays.add(Completer<void>());
          return delays.last.future;
        },
      );
      addTearDown(controller.dispose);
      await controller.open('circle');
      await controller.sendText('draft');
      expect(delays, hasLength(1));
    });

    test('while the retry waits', () async {
      await controller.open('circle');
      await _until(() => delays.length == 2);

      // The old retry ends without freeing the message for a third one.
      delays[0].complete();
      await Future<void>.delayed(Duration.zero);
      await controller.retryPending();
      expect(delays, hasLength(2));

      delays[1].complete();
      await _until(() => controller.state.messages.single.id == 'server');
      expect(api.keys, hasLength(2));
      expect(api.keys.toSet(), hasLength(1));
    });

    test('while the request of the retry runs', () async {
      final request = Completer<ChatMessage>();
      api.nextResult = request.future;
      delays[0].complete();
      await _until(() => api.keys.length == 2);

      await controller.open('circle');
      await _until(() => delays.length == 2);
      request.completeError(const ChatApiException(
          statusCode: null, code: 'ERR_REQUEST_FAILED', message: 'offline'));
      api.nextResult = null;
      await Future<void>.delayed(Duration.zero);

      delays[1].complete();
      await _until(() => controller.state.messages.single.id == 'server');
      expect(api.keys, hasLength(3));
      expect(api.keys.toSet(), hasLength(1));
    });
  });

  group('a failed reply', () {
    late _MemoryStorage storage;

    GroupChatController build(_ReplyApi api) {
      final controller = GroupChatController(
        api,
        _credentials,
        realtime: _Realtime(),
        pendingStore: PendingMessageStore(storage, userId: 'user'),
        retryDelay: (_) async {},
      );
      addTearDown(controller.dispose);
      return controller;
    }

    setUp(() => storage = _MemoryStorage());

    test('is retried by itself as the same reply', () async {
      final api = _ReplyApi(failuresBeforeSuccess: 2);
      final controller = build(api);
      await controller.open('circle');
      await controller.sendText('answer', replyToId: 'quoted');
      await _until(() => controller.state.messages.single.id == 'server');

      expect(api.replyTargets, ['quoted', 'quoted', 'quoted']);
      expect(api.keys.toSet(), hasLength(1));
    });

    test('is still a reply after the app restarts', () async {
      final first = build(_ReplyApi(failuresBeforeSuccess: 99));
      await first.open('circle');
      await first.sendText('answer', replyToId: 'quoted');
      await _until(() => first.state.terminalFailures.isNotEmpty);

      final api = _ReplyApi(failuresBeforeSuccess: 0);
      final second = build(api);
      await second.open('circle');
      await _until(() => second.state.messages.single.id == 'server');

      expect(api.replyTargets, ['quoted']);
    });

    test('stays a reply when its text is changed', () async {
      final api = _ReplyApi(failuresBeforeSuccess: 4);
      final controller = build(api);
      await controller.open('circle');
      await controller.sendText('answer', replyToId: 'quoted');
      await _until(() => controller.state.terminalFailures.isNotEmpty);

      await controller.editPending(
          controller.state.terminalFailures.keys.single, 'changed');

      expect(api.replyTargets.toSet(), {'quoted'});
      expect(controller.state.messages.single.id, 'server');
    });

    test('refused once, then timed out, keeps its key when unchanged',
        () async {
      final api = _ReplyApi(failuresBeforeSuccess: 3)
        ..refusal = const ChatApiException(
            statusCode: 409, code: 'ERR_REFUSED', message: 'refused');
      final controller = build(api);
      await controller.open('circle');
      await controller.sendText('answer', replyToId: 'quoted');
      final key = controller.state.terminalFailures.keys.single;

      api.refusal = null;
      await controller.retryPending();
      await controller.editPending(key, 'answer');

      expect(api.keys, List.filled(4, key));
      expect(controller.state.messages.single.id, 'server');
    });

    for (final (status, target) in [(404, 'none'), (409, 'quoted')]) {
      test('that got $status is sent to $target after an edit', () async {
        final first = build(_ReplyApi(failuresBeforeSuccess: 99));
        await first.open('circle');
        await first.sendText('answer', replyToId: 'quoted');
        await _until(() => first.state.terminalFailures.isNotEmpty);

        final api = _ReplyApi(failuresBeforeSuccess: 0)
          ..refusal = ChatApiException(
              statusCode: status, code: 'ERR_REFUSED', message: 'refused');
        final controller = build(api);
        await controller.open('circle');
        await _until(() => controller.state.terminalFailures.isNotEmpty);

        api.refusal = null;
        await controller.editPending(
            controller.state.terminalFailures.keys.single, 'changed');

        expect(api.replyTargets, ['quoted', target]);
        expect(controller.state.messages.single.id, 'server');
      });
    }
  });
}

Future<({String token, String sessionId, String userId})>
    _credentials() async =>
        (token: 'token', sessionId: 'session', userId: 'user');

Future<void> _until(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 2));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) fail('Timed out');
    await Future<void>.delayed(Duration.zero);
  }
}

class _DeliveryApi extends ChatApiClient {
  _DeliveryApi({required this.failuresBeforeSuccess}) : super(Dio());
  final int failuresBeforeSuccess;
  final keys = <String>[];
  int attempts = 0;
  bool rateLimited = false;
  bool hasMore = false;
  Future<ChatMessage>? nextResult;

  @override
  Future<ChatMessagePage> listMessages({
    required String token,
    required String sessionId,
    required String circleId,
    int? limit,
    String? before,
  }) async =>
      ChatMessagePage(
        messages: const [],
        hasMore: hasMore,
        nextBefore: hasMore ? 'cursor' : null,
      );

  @override
  Future<ChatMessage> sendTextMessage({
    required String token,
    required String sessionId,
    required String circleId,
    required String content,
    required String idempotencyKey,
    String? replyToId,
  }) async {
    keys.add(idempotencyKey);
    if (nextResult != null) return nextResult!;
    if (attempts++ < failuresBeforeSuccess) {
      if (rateLimited) {
        throw const ChatApiException(
          statusCode: 429,
          code: 'ERR_RATE_LIMITED',
          message: 'slow down',
          retryAfterSeconds: 60,
        );
      }
      throw const ChatApiException(
        statusCode: null,
        code: 'ERR_REQUEST_FAILED',
        message: 'offline',
      );
    }
    return ChatMessage(
      id: 'server',
      senderId: 'user',
      circleId: circleId,
      content: content,
      type: ChatMessageType.text,
      sentAt: DateTime.utc(2026),
      deliveryStatus: ChatDeliveryStatus.delivered,
    );
  }
}

class _ReplyApi extends _DeliveryApi {
  _ReplyApi({required super.failuresBeforeSuccess});
  final replyTargets = <String>[];
  ChatApiException? refusal;

  @override
  Future<ChatMessage> sendReplyMessage({
    required String token,
    required String sessionId,
    required String circleId,
    required String content,
    required String replyToId,
    required String idempotencyKey,
  }) {
    replyTargets.add(replyToId);
    if (refusal case final refusal?) throw refusal;
    return super.sendTextMessage(
      token: token,
      sessionId: sessionId,
      circleId: circleId,
      content: content,
      idempotencyKey: idempotencyKey,
    );
  }

  @override
  Future<ChatMessage> sendTextMessage({
    required String token,
    required String sessionId,
    required String circleId,
    required String content,
    required String idempotencyKey,
    String? replyToId,
  }) {
    replyTargets.add('none');
    return super.sendTextMessage(
      token: token,
      sessionId: sessionId,
      circleId: circleId,
      content: content,
      idempotencyKey: idempotencyKey,
    );
  }
}

class _Realtime implements ChatRealtimeClient {
  @override
  Stream<ChatRealtimeEvent> circleChatEvents(
    String circleId, {
    required String token,
    required String backendSessionId,
  }) =>
      const Stream.empty();
  @override
  Future<void> dispose() async {}
}

class _MemoryStorage extends FlutterSecureStorage {
  final values = <String, String>{};
  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    LinuxOptions? lOptions,
    WindowsOptions? wOptions,
  }) async =>
      values[key];
  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    LinuxOptions? lOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    LinuxOptions? lOptions,
    WindowsOptions? wOptions,
  }) async {
    values.remove(key);
  }
}
