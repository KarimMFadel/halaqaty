import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_discovery_controller.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_api_client.dart';

void main() {
  const circleId = 'circle-1';
  Future<({String token, String sessionId, String userId})>
      credentials() async =>
          (token: 'token', sessionId: 'session', userId: 'teacher-1');

  ChatDiscoveryController buildController(_DiscoveryApi api) =>
      ChatDiscoveryController(api, credentials);

  test('reply selection keeps a safe preview from the same conversation', () {
    final controller = buildController(_DiscoveryApi());
    addTearDown(controller.dispose);
    const target = ChatReplyPreview(
      id: 'target',
      senderName: 'أمينة',
      preview: 'السلام عليكم',
      deleted: false,
    );

    controller.selectReplyTarget(target);

    expect(controller.state.replyTarget?.id, target.id);
    expect(controller.state.replyTarget?.preview, 'السلام عليكم');
    expect(controller.state.replyTarget?.deleted, isFalse);
  });

  test('deleted reply target is redacted without preserving its content', () {
    final controller = buildController(_DiscoveryApi());
    addTearDown(controller.dispose);

    controller.selectReplyTarget(const ChatReplyPreview(
      id: 'deleted-target',
      senderName: 'Amina',
      preview: 'private text',
      deleted: true,
    ));

    expect(controller.state.replyTarget?.deleted, isTrue);
    expect(controller.state.replyTarget?.preview, isEmpty);
  });

  test('searches Arabic and Latin queries through retained group history',
      () async {
    final api = _DiscoveryApi()
      ..searchPages.addAll([
        _page([_message('arabic', content: 'مُحَمَّد')]),
        _page([_message('latin', content: 'Muhammad')]),
      ]);
    final controller = buildController(api);
    addTearDown(controller.dispose);

    await controller.search(circleId, 'محمد');
    expect(controller.state.searchResults.single.id, 'arabic');
    await controller.search(circleId, 'muhammad');
    expect(controller.state.searchResults.single.id, 'latin');

    expect(api.queries, ['محمد', 'muhammad']);
  });

  test('search ignores outdated success and failure after a newer query',
      () async {
    final api = _DeferredSearchApi();
    final controller = buildController(api);
    addTearDown(controller.dispose);

    final old = controller.search(circleId, 'old');
    await Future<void>.delayed(Duration.zero);
    final newer = controller.search(circleId, 'new');
    await Future<void>.delayed(Duration.zero);
    api.requests['new']!.complete(_page([_message('new')]));
    await newer;
    api.requests['old']!.completeError(StateError('old failed'));
    await old;
    expect(controller.state.searchResults.single.id, 'new');
    expect(controller.state.searchFailure, isNull);

    final pending = controller.search(circleId, 'pending');
    await Future<void>.delayed(Duration.zero);
    await controller.search(circleId, 'x');
    api.requests['pending']!.complete(_page([_message('stale')]));
    await pending;
    expect(controller.state.searchResults, isEmpty);
    expect(controller.state.searchFailure, isNull);
  });

  test('search and pinned requests preserve each others status and errors',
      () async {
    final api = _DeferredSearchApi();
    final controller = buildController(api);
    addTearDown(controller.dispose);
    api.pinFailure = const ChatApiException(
        statusCode: 503, code: 'ERR_UNAVAILABLE', message: 'offline');
    await controller.pin(circleId, 'pin');
    expect(controller.state.failure, ChatDiscoveryFailure.unavailable);
    final search = controller.search(circleId, 'hello');
    await Future<void>.delayed(Duration.zero);
    expect(controller.state.failure, ChatDiscoveryFailure.unavailable);
    api.pinnedRequest = Completer<List<ChatMessage>>();
    final pinned = controller.loadPinned(circleId);
    await Future<void>.delayed(Duration.zero);
    api.pinnedRequest!.complete([]);
    await pinned;
    api.pinnedRequest = null;
    expect(controller.state.searchStatus, ChatDiscoveryStatus.loading);
    api.requests['hello']!.completeError(StateError('failed'));
    await search;
    expect(controller.state.searchFailure, ChatDiscoveryFailure.unknown);
    await controller.loadPinned(circleId);
    expect(controller.state.searchFailure, ChatDiscoveryFailure.unknown);
    await controller.search(circleId, '');
    expect(controller.state.searchFailure, isNull);
  });

  test('keeps the server-provided pinned-bar order', () async {
    final api = _DiscoveryApi()
      ..pinned = [
        _message('pinned-5'),
        _message('pinned-4'),
        _message('pinned-3'),
        _message('pinned-2'),
        _message('pinned-1'),
      ];
    final controller = buildController(api);
    addTearDown(controller.dispose);

    await controller.loadPinned(circleId);

    expect(
      controller.state.pinnedMessages.map((message) => message.id),
      ['pinned-5', 'pinned-4', 'pinned-3', 'pinned-2', 'pinned-1'],
    );
  });

  test('surfaces the contracted conflict when a sixth message is pinned',
      () async {
    final api = _DiscoveryApi()
      ..pinFailure = const ChatApiException(
        statusCode: 409,
        code: 'ERR_CONFLICT',
        message: 'circle has reached the maximum of five pinned messages',
      );
    final controller = buildController(api);
    addTearDown(controller.dispose);

    await controller.pin(circleId, 'sixth');

    expect(controller.state.pinLimitReached, isTrue);
  });

  test('a refused pin reads the list again, and an unpin ends the limit notice',
      () async {
    final api = _DiscoveryApi()
      ..pinFailure = const ChatApiException(
          statusCode: 409, code: 'ERR_CONFLICT', message: 'five pinned')
      ..pinned = [for (var i = 1; i <= 5; i++) _message('pinned-$i')];
    final controller = buildController(api);
    addTearDown(controller.dispose);

    await controller.pin(circleId, 'sixth');
    expect(controller.state.pinLimitReached, isTrue);
    expect(controller.state.pinnedMessages, hasLength(5));

    await controller.unpin(circleId, 'pinned-1');
    expect(controller.state.pinLimitReached, isFalse);
    expect(controller.state.pinnedMessages, hasLength(4));
  });

  test('the message says whether it is pinned until the list loads', () async {
    final api = _DeferredSearchApi();
    final controller = buildController(api);
    addTearDown(controller.dispose);
    final pinned =
        _message('m1').copyWith(pinnedAt: DateTime.utc(2026, 9, 3, 13));
    expect(controller.state.isPinned(pinned), isTrue);

    await controller.loadPinned(circleId);
    expect(controller.state.isPinned(pinned), isFalse);
  });

  test('a list read before an unpin does not bring the pin back', () async {
    final api = _DeferredSearchApi()..pinned = [_message('m1')];
    final controller = buildController(api);
    addTearDown(controller.dispose);
    await controller.loadPinned(circleId);
    final old = api.pinnedRequest = Completer<List<ChatMessage>>();
    final reading = controller.refreshPins(circleId);
    await Future<void>.delayed(Duration.zero);

    await controller.unpin(circleId, 'm1');
    api
      ..pinnedRequest = null
      ..pinned = [_message('m2')];
    old.complete([_message('m1')]);
    await reading;
    expect(controller.state.pinnedMessages.single.id, 'm2');
  });

  test('search remains available when the circle is archived', () async {
    final api = _DiscoveryApi()
      ..searchPages.add(_page([_message('retained', content: 'ذكر')]));
    final controller = buildController(api);
    addTearDown(controller.dispose);

    controller.setReadOnly(true);
    await controller.search(circleId, 'ذكر');

    expect(controller.state.searchResults.single.id, 'retained');
  });

  test('reply send forwards the target and retains the draft on failure',
      () async {
    final api = _DiscoveryApi()
      ..replyFailure = const ChatApiException(
        statusCode: 503,
        code: 'ERR_UNAVAILABLE',
        message: 'private backend detail',
      );
    final controller = buildController(api);
    addTearDown(controller.dispose);
    controller.selectReplyTarget(const ChatReplyPreview(
      id: 'target',
      senderName: 'Amina',
      preview: 'hello',
      deleted: false,
    ));

    final sent = await controller.sendReply(circleId, 'draft');

    expect(sent, isFalse);
    expect(api.replyToIds, ['target']);
    expect(controller.state.draft, 'draft');
    expect(controller.state.errorMessage, isNot(contains('private backend')));
  });
}

ChatMessage _message(String id,
        {String content = 'text', String? senderName}) =>
    ChatMessage(
      id: id,
      senderId: 'sender-1',
      circleId: 'circle-1',
      content: content,
      type: ChatMessageType.text,
      sentAt: DateTime.utc(2026, 9, 14),
      deliveryStatus: ChatDeliveryStatus.delivered,
      senderName: senderName,
    );

ChatMessagePage _page(List<ChatMessage> messages) =>
    ChatMessagePage(messages: messages, hasMore: false);

class _DiscoveryApi implements ChatDiscoveryApi {
  final searchPages = <ChatMessagePage>[];
  final queries = <String>[];
  List<ChatMessage> pinned = const [];
  Object? pinFailure;
  Object? replyFailure;
  final replyToIds = <String?>[];

  @override
  Future<ChatMessage> sendReply({
    required String token,
    required String sessionId,
    required String circleId,
    required String content,
    required String? replyToId,
  }) async {
    replyToIds.add(replyToId);
    if (replyFailure != null) throw replyFailure!;
    throw UnimplementedError();
  }

  @override
  Future<ChatMessagePage> searchMessages({
    required String token,
    required String sessionId,
    required String circleId,
    required String query,
  }) async {
    queries.add(query);
    return searchPages.removeAt(0);
  }

  @override
  Future<List<ChatMessage>> listPinnedMessages({
    required String token,
    required String sessionId,
    required String circleId,
  }) async =>
      pinned;

  @override
  Future<ChatMessage> pinMessage({
    required String token,
    required String sessionId,
    required String circleId,
    required String messageId,
  }) async {
    if (pinFailure != null) throw pinFailure!;
    throw UnimplementedError();
  }

  @override
  Future<void> unpinMessage({
    required String token,
    required String sessionId,
    required String circleId,
    required String messageId,
  }) async {}
}

class _DeferredSearchApi extends _DiscoveryApi {
  final requests = <String, Completer<ChatMessagePage>>{};
  Completer<List<ChatMessage>>? pinnedRequest;

  @override
  Future<List<ChatMessage>> listPinnedMessages(
          {required String token,
          required String sessionId,
          required String circleId}) =>
      pinnedRequest?.future ??
      super.listPinnedMessages(
          token: token, sessionId: sessionId, circleId: circleId);

  @override
  Future<ChatMessagePage> searchMessages({
    required String token,
    required String sessionId,
    required String circleId,
    required String query,
  }) =>
      (requests[query] = Completer<ChatMessagePage>()).future;
}
