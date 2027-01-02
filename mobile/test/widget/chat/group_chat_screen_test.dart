import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_discovery_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_moderation_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/group_chat_controller.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_api_client.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_realtime_client.dart';
import 'package:halaqaty_mobile/features/chat/data/pending_message_store.dart';
import 'package:halaqaty_mobile/features/chat/presentation/chat_discovery_widgets.dart';
import 'package:halaqaty_mobile/features/chat/presentation/chat_widgets.dart';
import 'package:halaqaty_mobile/features/chat/presentation/group_chat_screen.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_detail_screen.dart';

import '../../helpers/halaqaty_test_app.dart';
import '../../helpers/small_phone.dart';
import '../../helpers/stub_auth_notifier.dart';

const _circleId = 'circle-1';
const _meId = 'me-1';
const _otherId = 'other-1';
const _circleName = 'حلقة الفجر';

ChatMessage _message(
  String id, {
  String content = 'نص',
  String senderId = _otherId,
  String? senderName = 'مريم',
  DateTime? sentAt,
  ChatDeliveryStatus status = ChatDeliveryStatus.delivered,
  DateTime? pinnedAt,
}) =>
    ChatMessage(
      id: id,
      senderId: senderId,
      circleId: _circleId,
      content: content,
      type: ChatMessageType.text,
      sentAt: sentAt ?? DateTime.utc(2026, 9, 3, 12),
      deliveryStatus: status,
      senderName: senderName,
      pinnedAt: pinnedAt,
    );

ChatMessagePage _page(
  List<ChatMessage> messages, {
  bool hasMore = false,
  String? nextBefore,
}) =>
    ChatMessagePage(
        messages: messages, hasMore: hasMore, nextBefore: nextBefore);

/// Authenticated stand-in so the screen can align own bubbles without
/// touching Firebase.
StubAuthNotifier _authenticatedAuth() => StubAuthNotifier(
      initialState: AuthState(
        status: AuthStatus.authenticated,
        sessionId: 'backend-session',
        user: BackendUser(
          termsVersion: currentTermsVersion,
          id: _meId,
          firebaseUid: 'fb-$_meId',
          preferredLanguage: 'ar',
          createdAt: DateTime.utc(2026, 1, 1),
        ),
      ),
    );

void main() {
  for (final direction in TextDirection.values) {
    testWidgets(
        'typing at 200% on a 320 dp phone keeps room for the messages '
        '(${direction.name})', (tester) async {
      await useSmallPhone(tester);
      final api = _FakeChatApi()
        ..pages.add(_page([
          _message('m2', content: 'الرسالة الثانية'),
          _message('m1', content: 'الرسالة الأولى'),
        ]));
      final discovery = ChatDiscoveryController(_FailingPinsApi(),
          () async => (token: 'token', sessionId: 'session', userId: _meId));
      await _pumpChat(tester,
          direction: direction,
          api: api,
          discovery: discovery,
          atLargeText: true);
      final rtl = direction == TextDirection.rtl;
      final failure = rtl ? 'تعذر تنفيذ طلب المحادثة' : 'Chat request failed';
      expect(find.text(failure), findsOneWidget);
      // Before typing, record and attach are icons that keep their names.
      for (final name in rtl
          ? ['تسجيل رسالة صوتية', 'إرفاق']
          : ['Record voice note', 'Attach']) {
        expect(find.byTooltip(name), findsOneWidget);
      }
      expect(find.text(rtl ? 'إرفاق' : 'Attach'), findsNothing);
      // Assistive services can still act on the icons.
      final semantics = tester.ensureSemantics();
      await tester.pump();
      tester.semantics.tap(find.semantics.byLabel(rtl ? 'إرفاق' : 'Attach'));
      await tester.pumpAndSettle();
      expect(find.text(rtl ? 'إرفاق صورة' : 'Attach photo'), findsOneWidget);
      Navigator.of(
              tester.element(find.text(rtl ? 'إرفاق صورة' : 'Attach photo')))
          .pop();
      await tester.pumpAndSettle();
      semantics.dispose();

      await tester.showKeyboard(find.byType(TextField));
      await openKeyboard(tester);
      await tester.enterText(find.byType(TextField), 'سلام ' * 60);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final keyboardTop = 640 - 280;
      final list = find.ancestor(
          of: find.text('الرسالة الثانية'), matching: find.byType(ListView));
      // More than two lines of 200% text, with the failure still shown.
      expect(tester.getSize(list).height, greaterThanOrEqualTo(110),
          reason: 'the messages shrink to a line while typing');
      expect(find.text('الرسالة الثانية').hitTestable(), findsOneWidget);
      final field = tester.getRect(find.byType(TextField));
      expect(field.bottom, lessThanOrEqualTo(keyboardTop));
      expect(field.height, lessThanOrEqualTo(120),
          reason: 'a long draft scrolls inside the composer');
      expect(find.bySemanticsLabel(rtl ? 'إرفاق' : 'Attach'), findsNothing,
          reason: 'attaching steps aside while typing at large text');

      // The failure can be put away to give the messages its room.
      await tester.tap(find.byTooltip(rtl ? 'إغلاق' : 'Dismiss'));
      await tester.pumpAndSettle();
      expect(find.text(failure), findsNothing);
      expect(tester.takeException(), isNull);
      expect(tester.getSize(list).height, greaterThanOrEqualTo(160));
    });
  }

  testWidgets('search shows results and errors inside the open dialog',
      (tester) async {
    final api = _FakeChatApi()..pages.add(_page([]));
    final discoveryApi = _SearchApi();
    final discovery = ChatDiscoveryController(discoveryApi,
        () async => (token: 'token', sessionId: 'session', userId: _meId));
    await _pumpChat(tester,
        direction: TextDirection.ltr, api: api, discovery: discovery);
    await tester.tap(find.byTooltip('Search chat'));
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    await tester.enterText(
        find.descendant(of: dialog, matching: find.byType(TextField)), 'hello');
    await tester.pumpAndSettle();
    expect(find.descendant(of: dialog, matching: find.text('Matching message')),
        findsOneWidget);
    await tester.enterText(
        find.descendant(of: dialog, matching: find.byType(TextField)),
        'failure');
    await tester.pumpAndSettle();
    expect(
        find.descendant(
            of: dialog,
            matching: find.text('Chat service is temporarily unavailable')),
        findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: dialog, matching: find.text('Matching message')),
        findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
  });

  testWidgets('access loss redacts search and rejects a pending response',
      (tester) async {
    final api = _FakeChatApi();
    final chat = _SeededChat(
        api, const GroupChatControllerState(status: GroupChatStatus.ready));
    final searchApi = _SearchApi();
    final discovery = ChatDiscoveryController(searchApi,
        () async => (token: 'token', sessionId: 'session', userId: _meId));
    await _pumpChat(tester,
        direction: TextDirection.ltr,
        api: api,
        controller: chat,
        discovery: discovery);
    await tester.tap(find.byTooltip('Search chat'));
    await tester.pumpAndSettle();
    final field = find.descendant(
        of: find.byType(AlertDialog), matching: find.byType(TextField));
    await tester.enterText(field, 'hello');
    await tester.pumpAndSettle();
    expect(find.text('Matching message'), findsOneWidget);
    searchApi.pending = Completer<ChatMessagePage>();
    await tester.enterText(field, 'pending');
    await tester.pump();
    chat.loseAccess();
    await tester.pump();
    expect(find.text('Matching message'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    searchApi.pending!
        .complete(_page([_message('late', content: 'Late private result')]));
    await tester.pumpAndSettle();
    expect(find.text('Late private result'), findsNothing);
    expect(discovery.state.searchResults, isEmpty);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.search))
            .onPressed,
        isNull);
  });

  for (final role in CircleRole.values) {
    testWidgets('only staff are offered pin and unpin (${role.name})',
        (tester) async {
      final api = _FakeChatApi()
        ..pages.add(_page([
          _message('pinned', pinnedAt: DateTime.utc(2026, 9, 3, 13)),
          _message('not-pinned'),
        ]));
      await _pumpChat(tester,
          direction: TextDirection.ltr,
          api: api,
          myRole: role,
          discovery: _discovery(_PinsApi(['pinned'])));

      expect(find.byType(ChatMessageBubble), findsNWidgets(2));
      final offered =
          role == CircleRole.teacher || role == CircleRole.supervisor
              ? findsOneWidget
              : findsNothing;
      for (final name in ['Pin message', 'Unpin message']) {
        expect(
            find.descendant(
                of: find.byType(ChatMessageBubble),
                matching: find.byTooltip(name)),
            offered);
      }
    });
  }

  testWidgets('a pin made here can be taken back at once', (tester) async {
    final api = _FakeChatApi()..pages.add(_page([_message('m1')]));
    final pins = _PinsApi([]);
    await _pumpChat(tester,
        direction: TextDirection.ltr,
        api: api,
        myRole: CircleRole.teacher,
        discovery: _discovery(pins));

    await tester.tap(find.byTooltip('Pin message'));
    await tester.pumpAndSettle();
    expect(pins.pinned, ['m1']);
    expect(find.byTooltip('Pin message'), findsNothing);

    await tester.tap(find.byTooltip('Unpin message'));
    await tester.pumpAndSettle();
    expect(pins.pinned, isEmpty);
    expect(find.byTooltip('Pin message'), findsOneWidget);
  });

  testWidgets('pins changed by others show after a reconnect', (tester) async {
    final realtime = _FakeChatRealtimeClient();
    final api = _FakeChatApi()
      ..pages.addAll([
        _page([_message('m1')]),
        _page([_message('m2'), _message('m1')]),
      ]);
    final pins = _PinsApi(['m1']);
    await _pumpChat(tester,
        direction: TextDirection.ltr,
        api: api,
        realtime: realtime,
        myRole: CircleRole.teacher,
        discovery: _discovery(pins));
    expect(find.byTooltip('Unpin message'), findsOneWidget);

    pins.pinned = ['m2'];
    realtime.emit(const ChatReconnectedEvent(eventId: 'e1'));
    await tester.pumpAndSettle();
    Finder inBubble(String id, String tooltip) => find.descendant(
        of: find.byWidgetPredicate(
            (widget) => widget is ChatMessageBubble && widget.message.id == id),
        matching: find.byTooltip(tooltip));
    expect(inBubble('m1', 'Pin message'), findsOneWidget);
    expect(inBubble('m2', 'Unpin message'), findsOneWidget);
  });

  testWidgets('a deleted message leaves the pinned bar and has no pin button',
      (tester) async {
    final chat = _SeededChat(
        _FakeChatApi(),
        GroupChatControllerState(
            status: GroupChatStatus.ready, messages: [_message('m1')]));
    final pins = _PinsApi(['m1']);
    await _pumpChat(tester,
        direction: TextDirection.ltr,
        api: _FakeChatApi(),
        controller: chat,
        myRole: CircleRole.teacher,
        discovery: _discovery(pins));
    expect(find.byType(ChatPinnedBar), findsOneWidget);

    pins.pinned = [];
    chat.handleRealtimeEvent(ChatMessageDeletedEvent(
        eventId: 'e1', messageId: 'm1', deletedAt: DateTime.utc(2026, 9, 4)));
    await tester.pumpAndSettle();
    expect(find.byType(ChatPinnedBar), findsNothing);
    expect(find.byTooltip('Pin message'), findsNothing);
    expect(find.byTooltip('Unpin message'), findsNothing);
  });

  testWidgets(
      'renders message text literally without interpreting markup (RTL + LTR)',
      (tester) async {
    final semantics = tester.ensureSemantics();
    for (final direction in TextDirection.values) {
      final labels = _ChatLabels(direction == TextDirection.rtl);
      final api = _FakeChatApi()
        ..pages.add(_page([
          _message('m1',
              content: "<script>alert('x')</script>", senderName: 'مريم'),
          _message('m2', content: 'b <i>bold</i> & "quotes"', senderName: null),
        ]));
      await _pumpChat(tester, direction: direction, api: api);

      // Raw markup is shown as plain text, never interpreted or stripped.
      expect(find.text("<script>alert('x')</script>"), findsOneWidget);
      expect(find.text('b <i>bold</i> & "quotes"'), findsOneWidget);

      // Sender attribution uses the name, with a neutral fallback when the
      // server omits it; sender ids are never rendered.
      expect(find.bySemanticsLabel('مريم'), findsOneWidget);
      expect(find.bySemanticsLabel(labels.memberFallback), findsOneWidget);
      expect(find.textContaining(_otherId), findsNothing);
    }
    semantics.dispose();
  });

  for (final (direction, readBy, member) in [
    (TextDirection.rtl, 'قرأها', 'عضو'),
    (TextDirection.ltr, 'Read by', 'Member'),
  ]) {
    testWidgets(
        'T101: the sender sees who read their message (${direction.name})',
        (tester) async {
      final semantics = tester.ensureSemantics();
      final own = ChatMessage(
        id: 'own',
        senderId: _meId,
        circleId: _circleId,
        content: 'سؤال',
        type: ChatMessageType.text,
        sentAt: DateTime.utc(2026, 9, 3, 12),
        deliveryStatus: ChatDeliveryStatus.read,
        readReceipts: [
          ChatReadReceipt(
              readerId: _otherId, readAt: DateTime.utc(2026, 9, 3, 12, 1)),
          ChatReadReceipt(
              readerId: 'left-the-circle',
              readAt: DateTime.utc(2026, 9, 3, 12, 2)),
        ],
      );
      final other = _message('theirs', sentAt: DateTime.utc(2026, 9, 3, 11));
      final api = _FakeChatApi()..pages.add(_page([own, other]));
      final chat = GroupChatController(
        api,
        () async =>
            (token: 'token', sessionId: 'backend-session', userId: _meId),
        realtime: _FakeChatRealtimeClient(),
      );
      await tester.pumpWidget(ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((_) => _authenticatedAuth()),
          circleMembersProvider(_circleId).overrideWith((_) async => [
                CircleMember(
                  userId: _otherId,
                  displayName: 'مريم',
                  role: CircleRole.student,
                  joinedAt: DateTime.utc(2026, 1, 1),
                ),
              ]),
          groupChatControllerProvider(_circleId).overrideWith((_) => chat),
        ],
        child: MaterialApp(
          home: Directionality(
            textDirection: direction,
            child: const GroupChatScreen(circleId: _circleId),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      // Only the sender's own message offers the list.
      expect(find.bySemanticsLabel(readBy), findsOneWidget);
      await tester.tap(find.bySemanticsLabel(readBy));
      await tester.pumpAndSettle();
      expect(find.textContaining('مريم · '), findsOneWidget);
      expect(find.textContaining('$member · '), findsOneWidget);
      semantics.dispose();
    });
  }

  testWidgets('teacher can delete another member message', (tester) async {
    final message = _message('other-message');
    final api = _FakeChatApi()..pages.add(_page([message]));
    final chat = GroupChatController(
      api,
      () async => (token: 'token', sessionId: 'backend-session', userId: _meId),
      realtime: _FakeChatRealtimeClient(),
    );
    final moderation = ChatModerationController(
      api,
      () async => (token: 'token', sessionId: 'backend-session', userId: _meId),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((_) => _authenticatedAuth()),
          circleMembersProvider(_circleId).overrideWith(
            (_) => Future.value([
              CircleMember(
                userId: _meId,
                displayName: 'Teacher',
                role: CircleRole.teacher,
                joinedAt: DateTime.utc(2026, 1, 1),
              ),
            ]),
          ),
          groupChatControllerProvider(_circleId).overrideWith((_) => chat),
          chatModerationControllerProvider.overrideWith((_) => moderation),
        ],
        child: const MaterialApp(
          home: GroupChatScreen(circleId: _circleId),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.bySemanticsLabel('Delete message'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Delete message'));
    await tester.pumpAndSettle();

    expect(api.deletedCircleMessageId, message.id);
    expect(find.text('Message deleted'), findsOneWidget);
  });

  testWidgets(
      'composer validation: empty and overlong disable send, counter and '
      'error label shown, valid text sends once (RTL + LTR)', (tester) async {
    final semantics = tester.ensureSemantics();
    for (final direction in TextDirection.values) {
      final labels = _ChatLabels(direction == TextDirection.rtl);
      final api = _FakeChatApi()
        ..pages.add(_page([]))
        ..nextSendResult = _message('server-1',
            content: 'مرحبا', senderId: _meId, senderName: null);
      await _pumpChat(tester, direction: direction, api: api);
      final field = _editableWithin(labels.composerHint);

      // Empty composer: send is a disabled no-op.
      await tester.tap(find.bySemanticsLabel(labels.send), warnIfMissed: false);
      await tester.pump();
      expect(api.sentContents, isEmpty);

      // Overlong composer: counter plus live-region error label, still no-op.
      await tester.enterText(field, 'x' * 4001);
      await tester.pump();
      expect(find.text(labels.tooLong), findsOneWidget);
      expect(find.text(labels.counter(4001)), findsOneWidget);
      expect(
        tester
            .getSemantics(find.bySemanticsLabel(labels.tooLong))
            .flagsCollection
            .isLiveRegion,
        isTrue,
      );
      await tester.tap(find.bySemanticsLabel(labels.send), warnIfMissed: false);
      await tester.pump();
      expect(api.sentContents, isEmpty);

      // Valid text: sends once, clears the field, and the accepted server
      // projection replaces the optimistic item.
      await tester.enterText(field, 'مرحبا');
      await tester.pump();
      expect(find.text(labels.counter(5)), findsOneWidget);
      await tester.tap(find.bySemanticsLabel(labels.send));
      await tester.pumpAndSettle();

      expect(api.sentContents, ['مرحبا']);
      expect(api.sentIdempotencyKeys, hasLength(1));
      // Exactly one "مرحبا": the bubble. The composer was cleared.
      expect(find.text('مرحبا'), findsOneWidget);
      expect(find.bySemanticsLabel(labels.statusDelivered), findsOneWidget);
      expect(find.text(labels.counter(5)), findsNothing);
    }
    semantics.dispose();
  });

  testWidgets('composer emits typing start and stop for its open circle',
      (tester) async {
    final api = _FakeChatApi()..pages.add(_page([]));
    final realtime = _FakeChatRealtimeClient();
    await _pumpChat(tester,
        direction: TextDirection.ltr, api: api, realtime: realtime);

    final field = _editableWithin('Write a message');
    await tester.enterText(field, 'typing');
    await tester.pump();
    await tester.enterText(field, '');
    await tester.pump();

    expect(realtime.typing, [true, false]);
  });

  testWidgets('successful group send stops typing', (tester) async {
    final api = _FakeChatApi()
      ..pages.add(_page([]))
      ..nextSendResult = _message('sent', content: 'hello', senderId: _meId);
    final realtime = _FakeChatRealtimeClient();
    await _pumpChat(tester,
        direction: TextDirection.ltr, api: api, realtime: realtime);
    await tester.enterText(_editableWithin('Write a message'), 'hello');
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Send'));
    await tester.pumpAndSettle();
    expect(realtime.typing, [true, false]);
  });

  testWidgets(
      'composer keeps a failed draft that was not queued and retries from it '
      '(RTL + LTR)', (tester) async {
    for (final direction in TextDirection.values) {
      final labels = _ChatLabels(direction == TextDirection.rtl);
      final api = _FakeChatApi()
        ..pages.add(_page([]))
        ..sendFailure = StateError('send rejected');
      await _pumpChat(tester, direction: direction, api: api);
      final field = _editableWithin(labels.composerHint);

      await tester.enterText(field, 'مرحبا');
      await tester.pump();
      await tester.tap(find.bySemanticsLabel(labels.send));
      await tester.pumpAndSettle();

      // Rejected send: the draft stays in the composer for retry.
      expect(api.sentContents, ['مرحبا']);
      expect(tester.widget<EditableText>(field).controller.text, 'مرحبا');

      // The preserved draft can be retried once the failure clears.
      api.sendFailure = null;
      api.nextSendResult = _message('server-1',
          content: 'مرحبا', senderId: _meId, senderName: null);
      await tester.tap(find.bySemanticsLabel(labels.send));
      await tester.pumpAndSettle();
      expect(api.sentContents, ['مرحبا', 'مرحبا']);
      expect(tester.widget<EditableText>(field).controller.text, isEmpty);
    }
  });

  testWidgets('a group reply that times out is queued once and leaves the box',
      (tester) async {
    final store = PendingMessageStore(_MemorySecureStorage(), userId: _meId);
    final api = _FakeChatApi()
      ..pages.add(_page([]))
      ..sendFailure = const ChatApiException(
          statusCode: null, code: 'ERR_REQUEST_FAILED', message: 'timeout');
    final chat = GroupChatController(
      api,
      () async => (token: 'token', sessionId: 'session', userId: _meId),
      realtime: _FakeChatRealtimeClient(),
      pendingStore: store,
      retryDelay: (_) => Completer<void>().future,
    );
    final discovery = ChatDiscoveryController(_SearchApi(),
        () async => (token: 'token', sessionId: 'session', userId: _meId));
    await _pumpChat(tester,
        direction: TextDirection.rtl,
        api: api,
        controller: chat,
        discovery: discovery);
    discovery.selectReplyTarget(const ChatReplyPreview(
      id: 'quoted',
      senderName: 'Amina',
      preview: 'Quoted words',
      deleted: false,
    ));
    final field = _editableWithin('اكتب رسالة');
    await tester.enterText(field, 'مرحبا');
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('إرسال'));
    await tester.pumpAndSettle();

    // The thread holds the message now, so a second press has nothing to send.
    expect(tester.widget<EditableText>(field).controller.text, isEmpty);
    expect(find.textContaining('Quoted words'), findsNothing);
    await tester.tap(find.bySemanticsLabel('إرسال'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(api.sentIdempotencyKeys, hasLength(1));
    final queued = (await store.loadAll()).single;
    expect(queued.content, 'مرحبا');
    expect(queued.replyToId, 'quoted');
    expect(chat.state.messages.single.id, queued.idempotencyKey);
  });

  testWidgets(
      'send is disabled while a send is in flight and the draft is kept '
      'until acceptance (RTL + LTR)', (tester) async {
    final semantics = tester.ensureSemantics();
    for (final direction in TextDirection.values) {
      final labels = _ChatLabels(direction == TextDirection.rtl);
      final sendGate = Completer<ChatMessage>();
      final api = _FakeChatApi()
        ..pages.add(_page([]))
        ..pendingSend = sendGate;
      await _pumpChat(tester, direction: direction, api: api);
      final field = _editableWithin(labels.composerHint);

      await tester.enterText(field, 'مرحبا');
      await tester.pump();
      await tester.tap(find.bySemanticsLabel(labels.send));
      await tester.pump();

      // In flight: the draft is still in the field (clearing waits for
      // acceptance) and the send button is disabled, so a second tap is a
      // no-op instead of a duplicate message.
      expect(tester.widget<EditableText>(field).controller.text, 'مرحبا');
      await tester.tap(find.bySemanticsLabel(labels.send), warnIfMissed: false);
      await tester.pump();
      expect(api.sentContents, hasLength(1));

      sendGate.complete(_message('server-1',
          content: 'مرحبا', senderId: _meId, senderName: null));
      await tester.pumpAndSettle();
      expect(api.sentContents, hasLength(1));
      expect(tester.widget<EditableText>(field).controller.text, isEmpty);
    }
    semantics.dispose();
  });

  testWidgets('group send preserves a draft edited while waiting (RTL + LTR)',
      (tester) async {
    final semantics = tester.ensureSemantics();
    for (final direction in TextDirection.values) {
      final labels = _ChatLabels(direction == TextDirection.rtl);
      final sendGate = Completer<ChatMessage>();
      final api = _FakeChatApi()
        ..pages.add(_page([]))
        ..pendingSend = sendGate;
      await _pumpChat(tester, direction: direction, api: api);
      final field = _editableWithin(labels.composerHint);
      await tester.enterText(field, 'first');
      await tester.pump();
      await tester.tap(find.bySemanticsLabel(labels.send));
      await tester.pump();
      await tester.enterText(field, 'next draft');
      await tester.pump();
      sendGate.complete(_message('server-1',
          content: 'first', senderId: _meId, senderName: null));
      await tester.pumpAndSettle();
      expect(tester.widget<EditableText>(field).controller.text, 'next draft');
    }
    semantics.dispose();
  });

  for (final (direction, member, replyTo, cancel) in [
    (TextDirection.rtl, 'عضو', 'الرد على عضو', 'إلغاء الرد'),
    (TextDirection.ltr, 'Member', 'Reply to Member', 'Cancel reply'),
  ]) {
    testWidgets(
        'a sender with no name reads $member and a reply can be cancelled '
        '(${direction.name})', (tester) async {
      final semantics = tester.ensureSemantics();
      final api = _FakeChatApi()
        ..pages.add(
            _page([_message('m1', content: 'سؤال', senderName: 'Member')]));
      await _pumpChat(tester, direction: direction, api: api);

      expect(find.textContaining(member), findsWidgets);
      if (direction == TextDirection.rtl) {
        expect(find.textContaining('Member'), findsNothing);
      }

      // Someone else's message opens the menu; Reply is its first item.
      await tester.longPress(find.text('سؤال'));
      await tester.pumpAndSettle();
      await tester
          .tap(find.text(direction == TextDirection.rtl ? 'رد' : 'Reply'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel(replyTo), findsOneWidget);

      await tester.tap(find.byTooltip(cancel));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel(replyTo), findsNothing);
      expect(find.byTooltip(cancel), findsNothing);
      semantics.dispose();
    });
  }

  testWidgets('group send preserves a reply selected while it is pending',
      (tester) async {
    final sendGate = Completer<ChatMessage>();
    final api = _FakeChatApi()
      ..pages.add(_page([]))
      ..pendingSend = sendGate;
    final discovery = ChatDiscoveryController(_SearchApi(),
        () async => (token: 'token', sessionId: 'session', userId: _meId));
    await _pumpChat(tester,
        direction: TextDirection.ltr, api: api, discovery: discovery);
    await tester.enterText(_editableWithin('Write a message'), 'first');
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Send'));
    await tester.pump();
    discovery.selectReplyTarget(const ChatReplyPreview(
      id: 'new-reply',
      senderName: 'Amina',
      preview: 'New target',
      deleted: false,
    ));
    await tester.pump();
    sendGate.complete(_message('server-1', content: 'first', senderId: _meId));
    await tester.pumpAndSettle();
    expect(find.textContaining('New target'), findsOneWidget);
  });

  testWidgets(
      'keeps deterministic order with newest at the bottom, pages older '
      'history on demand, and dedups repeated realtime events (RTL + LTR)',
      (tester) async {
    final semantics = tester.ensureSemantics();
    for (final direction in TextDirection.values) {
      final labels = _ChatLabels(direction == TextDirection.rtl);
      final api = _FakeChatApi()
        ..pages.add(_page([
          _message('m2',
              content: 'الأحدث', sentAt: DateTime.utc(2026, 9, 3, 12, 5)),
          _message('m1', content: 'الأقدم'),
        ], hasMore: true, nextBefore: 'cursor-1'))
        ..pages.add(_page([
          _message('m0',
              content: 'الأقدم جدًا', sentAt: DateTime.utc(2026, 9, 3, 11)),
        ]));
      final realtime = _FakeChatRealtimeClient();
      final chat = await _pumpChat(tester,
          direction: direction, api: api, realtime: realtime);

      // Newest-first page order renders oldest-at-top, newest-at-bottom.
      expect(
        tester.getCenter(find.text('الأقدم')).dy,
        lessThan(tester.getCenter(find.text('الأحدث')).dy),
      );

      // The pagination trigger loads the older page through the cursor.
      await tester.tap(find.bySemanticsLabel(labels.loadOlder));
      await tester.pumpAndSettle();
      expect(
        api.listCalls.singleWhere((call) => call.before != null).before,
        'cursor-1',
      );
      expect(find.text('الأقدم جدًا'), findsOneWidget);
      // No more pages: the trigger disappears.
      expect(find.bySemanticsLabel(labels.loadOlder), findsNothing);

      // An at-least-once realtime delivery (two distinct event ids, one
      // message id) projects exactly one visible message.
      final live = _message('m3',
          content: 'الرسالة الحية', sentAt: DateTime.utc(2026, 9, 3, 12, 10));
      realtime.emit(ChatMessageEvent(eventId: 'event-1', message: live));
      realtime.emit(ChatMessageEvent(eventId: 'event-2', message: live));
      await tester.pump();
      expect(find.text('الرسالة الحية'), findsOneWidget);
      expect(
        chat.state.messages.where((message) => message.id == 'm3'),
        hasLength(1),
      );
    }
    semantics.dispose();
  });

  testWidgets('scrolls a newly sent message into view after paging history',
      (tester) async {
    final api = _FakeChatApi()
      ..pages.add(_page(
          List.generate(
            30,
            (index) => _message('m$index', content: 'message-$index'),
          ),
          hasMore: true,
          nextBefore: 'older'))
      ..pages.add(_page([_message('older', content: 'older-message')]))
      ..nextSendResult = _message('sent',
          content: 'sent-message', senderId: _meId, senderName: null);
    await _pumpChat(tester, direction: TextDirection.ltr, api: api);

    await tester.tap(find.bySemanticsLabel('Load older messages'));
    await tester.pumpAndSettle();
    expect(api.listCalls.last.before, 'older');
    await tester.drag(find.byType(ListView), const Offset(0, 5000));
    await tester.pumpAndSettle();

    await tester.enterText(_editableWithin('Write a message'), 'sent-message');
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Send'));
    await tester.pumpAndSettle();

    expect(api.sentContents, ['sent-message']);
    final sentBubble = find.descendant(
      of: find.byType(ChatMessageBubble),
      matching: find.text('sent-message'),
    );
    expect(sentBubble, findsOneWidget);
    expect(tester.getBottomLeft(sentBubble).dy,
        lessThanOrEqualTo(tester.getTopLeft(find.byType(ChatComposer)).dy));
  });

  testWidgets(
      'labels every delivery status with icon and text, never color alone '
      '(RTL + LTR)', (tester) async {
    final semantics = tester.ensureSemantics();
    for (final direction in TextDirection.values) {
      final labels = _ChatLabels(direction == TextDirection.rtl);
      final statusLabel = {
        ChatDeliveryStatus.pending: labels.statusPending,
        ChatDeliveryStatus.sent: labels.statusSent,
        ChatDeliveryStatus.delivered: labels.statusDelivered,
        ChatDeliveryStatus.read: labels.statusRead,
      };
      final api = _FakeChatApi()
        ..pages.add(_page([
          for (final (index, status) in ChatDeliveryStatus.values.indexed)
            _message('own-$index',
                content: 'رسالة $index',
                senderId: _meId,
                senderName: null,
                status: status),
        ]));
      await _pumpChat(tester, direction: direction, api: api);

      for (final label in statusLabel.values) {
        expect(find.bySemanticsLabel(label), findsOneWidget);
        // Meaning is carried by icon plus text, not color alone.
        expect(
          find.descendant(
            of: find.bySemanticsLabel(label),
            matching: find.byType(Icon),
          ),
          findsOneWidget,
        );
      }
    }
    semantics.dispose();
  });

  testWidgets(
      'deterministic loading, empty, and error states with safe copy '
      '(RTL + LTR)', (tester) async {
    final semantics = tester.ensureSemantics();
    for (final direction in TextDirection.values) {
      final labels = _ChatLabels(direction == TextDirection.rtl);

      // Loading: spinner plus label while the first page is in flight.
      final pendingPage = Completer<ChatMessagePage>();
      final pendingApi = _FakeChatApi()..pendingPage = pendingPage;
      await _pumpChat(tester,
          direction: direction, api: pendingApi, settle: false);
      expect(find.text(labels.loading), findsOneWidget);
      expect(find.byType(HalaqatyLoading), findsOneWidget);
      pendingPage.complete(_page([_message('m1')]));
      await tester.pumpAndSettle();
      expect(find.text('نص'), findsOneWidget);

      // Empty: deterministic guidance; the composer stays available.
      final emptyApi = _FakeChatApi()..pages.add(_page([]));
      await _pumpChat(tester, direction: direction, api: emptyApi);
      await tester.pumpAndSettle();
      expect(find.text(labels.empty), findsOneWidget);
      expect(find.bySemanticsLabel(labels.composerHint), findsOneWidget);

      // Error: safe localized copy, never the raw failure, with retry.
      // The credentials fake fails the first open entirely (history load
      // AND realtime subscribe), so no live subscription exists; retrying
      // re-opens without the fake-clock-incompatible awaited stream cancel.
      // The third call succeeds, proving retry recovers to ready.
      final failingApi = _FakeChatApi()..pages.add(_page([_message('m1')]));
      var credentialCalls = 0;
      final errorChat = GroupChatController(
        failingApi,
        () async {
          credentialCalls++;
          if (credentialCalls <= 2) {
            throw StateError('auth backend secret');
          }
          return (token: 'token', sessionId: 'backend-session', userId: _meId);
        },
        realtime: _FakeChatRealtimeClient(),
      );
      await _pumpChat(tester,
          direction: direction, api: failingApi, controller: errorChat);
      await tester.pumpAndSettle();
      expect(errorChat.state.status, GroupChatStatus.error);
      expect(find.text(labels.historyError), findsOneWidget);
      expect(find.textContaining('auth backend secret'), findsNothing);
      expect(find.bySemanticsLabel(labels.retry), findsOneWidget);

      await tester.tap(find.bySemanticsLabel(labels.retry));
      await tester.pumpAndSettle();
      expect(errorChat.state.status, GroupChatStatus.ready);
      expect(find.text('نص'), findsOneWidget);
    }
    semantics.dispose();
  });

  testWidgets(
      'aligns own bubbles to the directional end and keeps controls '
      'uncut with 48dp targets (RTL + LTR)', (tester) async {
    final semantics = tester.ensureSemantics();
    for (final direction in TextDirection.values) {
      final labels = _ChatLabels(direction == TextDirection.rtl);
      final api = _FakeChatApi()
        ..pages.add(_page([
          _message('mine', content: 'مني', senderId: _meId, senderName: null),
          _message('theirs', content: 'من مريم'),
        ], hasMore: true, nextBefore: 'cursor-1'));
      await _pumpChat(tester, direction: direction, api: api);

      final own = tester.getCenter(find.text('مني'));
      final other = tester.getCenter(find.text('من مريم'));
      if (direction == TextDirection.rtl) {
        expect(own.dx, lessThan(other.dx),
            reason: 'own messages sit on the directional end (left in RTL)');
      } else {
        expect(own.dx, greaterThan(other.dx),
            reason: 'own messages sit on the directional end (right in LTR)');
      }

      // Interactive controls meet the target size and stay fully on-screen.
      final screen = tester.getSize(find.byType(GroupChatScreen));
      for (final control in [
        find.bySemanticsLabel(labels.send),
        find.bySemanticsLabel(labels.loadOlder),
      ]) {
        final target = tester.getSize(control);
        expect(target.width, greaterThanOrEqualTo(48));
        expect(target.height, greaterThanOrEqualTo(48));
        final rect = tester.getRect(control);
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.top, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(screen.width));
        expect(rect.bottom, lessThanOrEqualTo(screen.height));
      }
      final field = tester.getRect(_editableWithin(labels.composerHint));
      expect(field.left, greaterThanOrEqualTo(0));
      expect(field.right, lessThanOrEqualTo(screen.width));
    }
    semantics.dispose();
  });

  testWidgets(
      'terminal send failure keeps the draft visible with edit, discard, and '
      'retry affordances (RTL + LTR)', (tester) async {
    final semantics = tester.ensureSemantics();
    for (final direction in TextDirection.values) {
      final labels = _ChatLabels(direction == TextDirection.rtl);
      final api = _FakeChatApi()
        ..pages.add(_page([]))
        ..sendFailure = const ChatApiException(
            statusCode: 422, code: 'ERR_VALIDATION_FAILED', message: 'invalid');
      final chat = GroupChatController(
        api,
        () async =>
            (token: 'token', sessionId: 'backend-session', userId: _meId),
        realtime: _FakeChatRealtimeClient(),
        pendingStore:
            PendingMessageStore(_MemorySecureStorage(), userId: _meId),
      );
      await _pumpChat(tester, direction: direction, api: api, controller: chat);

      await tester.enterText(_editableWithin(labels.composerHint), 'مسودة');
      await tester.pump();
      await tester.tap(find.bySemanticsLabel(labels.send));
      await tester.pumpAndSettle();

      // FR-008: a terminal failure stays visible for edit/discard; meaning
      // never depends on color alone and controls are labeled. The draft
      // appears once: the failed bubble holds it, not the composer.
      expect(api.sentContents, ['مسودة']);
      expect(find.text('مسودة'), findsOneWidget);
      expect(find.bySemanticsLabel(labels.sendFailed), findsOneWidget);
      expect(find.bySemanticsLabel(labels.editDraft), findsOneWidget);
      expect(find.bySemanticsLabel(labels.discardDraft), findsOneWidget);
      expect(find.bySemanticsLabel(labels.retry), findsOneWidget);

      await tester.tap(find.bySemanticsLabel(labels.discardDraft));
      await tester.pumpAndSettle();
      expect(find.text('مسودة'), findsNothing);
    }
    semantics.dispose();
  });

  testWidgets(
      'a terminally failed draft shows the failure strip instead of the '
      'pending badge (RTL + LTR)', (tester) async {
    final semantics = tester.ensureSemantics();
    for (final direction in TextDirection.values) {
      final labels = _ChatLabels(direction == TextDirection.rtl);
      final api = _FakeChatApi()
        ..pages.add(_page([]))
        ..sendFailure = const ChatApiException(
            statusCode: 422, code: 'ERR_VALIDATION_FAILED', message: 'invalid');
      final chat = GroupChatController(
        api,
        () async =>
            (token: 'token', sessionId: 'backend-session', userId: _meId),
        realtime: _FakeChatRealtimeClient(),
        pendingStore:
            PendingMessageStore(_MemorySecureStorage(), userId: _meId),
      );
      await _pumpChat(tester, direction: direction, api: api, controller: chat);

      await tester.enterText(_editableWithin(labels.composerHint), 'مسودة');
      await tester.pump();
      await tester.tap(find.bySemanticsLabel(labels.send));
      await tester.pumpAndSettle();

      // One message never claims "sending" and "failed" at once: the failure
      // strip replaces the delivery badge for a terminally failed draft.
      expect(find.bySemanticsLabel(labels.sendFailed), findsOneWidget);
      expect(find.bySemanticsLabel(labels.statusPending), findsNothing);
    }
    semantics.dispose();
  });

  testWidgets(
      'access loss is terminal: honest copy and safe exit, never a retry '
      '(RTL + LTR)', (tester) async {
    final semantics = tester.ensureSemantics();
    for (final direction in TextDirection.values) {
      final labels = _ChatLabels(direction == TextDirection.rtl);
      final api = _FakeChatApi();
      // Seeded terminal state: driving a real controller to accessLost would
      // await a realtime-stream cancel that never completes under the fake
      // test clock (the open-path 403 mapping is controller-covered).
      final chat = _SeededChat(
        api,
        const GroupChatControllerState(status: GroupChatStatus.accessLost),
      );
      await _pumpChat(tester, direction: direction, api: api, controller: chat);

      expect(chat.state.status, GroupChatStatus.accessLost);
      expect(find.text(labels.accessLost), findsOneWidget);
      expect(find.bySemanticsLabel(labels.back), findsOneWidget);
      expect(find.bySemanticsLabel(labels.retry), findsNothing);
    }
    semantics.dispose();
  });

  testWidgets('the delete affordance stays legible on the own bubble',
      (tester) async {
    final message = _message(
      'own-recent',
      senderId: _meId,
      senderName: null,
      sentAt: DateTime.now().toUtc(),
    );
    final api = _FakeChatApi()..pages.add(_page([message]));
    await _pumpChat(tester, direction: TextDirection.ltr, api: api);

    final button = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.delete_outline));
    final scheme =
        Theme.of(tester.element(find.byType(GroupChatScreen))).colorScheme;
    // The button renders inside the primaryContainer bubble; the default
    // onSurfaceVariant icon color fails contrast there in light mode.
    expect(button.style?.foregroundColor?.resolve(const {}), scheme.onSurface);
  });

  testWidgets('leaving the screen disposes the circle chat controller',
      (tester) async {
    final api = _FakeChatApi()..pages.add(_page([_message('m1')]));
    final chat = _DisposalTrackingChat(
      api,
      () async => (token: 'token', sessionId: 'backend-session', userId: _meId),
      realtime: _FakeChatRealtimeClient(),
    );
    await _pumpChat(tester,
        direction: TextDirection.ltr, api: api, controller: chat);
    expect(chat.disposed, isFalse);

    // Replace only the screen; the surrounding scope (like the app root)
    // survives, so disposal must come from the provider's own lifecycle
    // instead of the whole container going away.
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((_) => _authenticatedAuth()),
          groupChatControllerProvider(_circleId).overrideWith((_) => chat),
        ],
        child: const Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox.shrink(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(chat.disposed, isTrue);
  });

  testWidgets('circle details navigates into the group chat (RTL + LTR)',
      (tester) async {
    for (final direction in TextDirection.values) {
      final api = _FakeChatApi()..pages.add(_page([_message('m1')]));
      final chat = GroupChatController(
        api,
        () async =>
            (token: 'token', sessionId: 'backend-session', userId: _meId),
        realtime: _FakeChatRealtimeClient(),
      );

      // Unmount the previous direction's tree so this iteration mounts a
      // fresh screen with its own controller (element reuse would skip
      // initState and keep the previous projection).
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith((_) => _authenticatedAuth()),
            circleDetailProvider(_circleId).overrideWith(
              (_) => Future.value(_circle()),
            ),
            // Authenticated users make the screen watch members; mock it so
            // no unmocked provider (Firebase) is ever consulted.
            circleMembersProvider(_circleId)
                .overrideWith((_) => Future.value(const <CircleMember>[])),
            groupChatControllerProvider(_circleId).overrideWith((_) => chat),
          ],
          child: MaterialApp(
            home: Directionality(
              textDirection: direction,
              child: CircleDetailScreen(circleId: _circleId),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // The chat tile sits below the fold in the details ListView.
      await tester.scrollUntilVisible(
        find.byKey(const Key('openCircleChat')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('openCircleChat')));
      await tester.pumpAndSettle();

      expect(find.byType(GroupChatScreen), findsOneWidget);
      expect(find.text(_circleName), findsOneWidget);
      expect(find.text('نص'), findsOneWidget);
      // Composer presence at widget level; its Semantics labels are covered
      // exhaustively (both directions) in the composer validation test —
      // pushed-route semantics flushing is unreliable under the fake clock.
      expect(find.byType(TextField), findsOneWidget);
    }
  });
}

/// Pumps the group chat screen with a real controller over fake transports.
/// Returns the controller for state assertions; disposal is owned by the
/// ProviderScope, so the test never disposes it a second time.
///
/// [settle] is false for states with a continuously animating indicator
/// (loading), where `pumpAndSettle` would time out on the spinner.
///
/// A placeholder tree is pumped first: consecutive pumps of an identical
/// widget structure would otherwise reuse the element tree, skip initState,
/// and keep projecting the previous controller's state.
Future<GroupChatController> _pumpChat(
  WidgetTester tester, {
  required TextDirection direction,
  required _FakeChatApi api,
  ChatRealtimeClient? realtime,
  bool settle = true,
  GroupChatController? controller,
  ChatDiscoveryController? discovery,
  bool atLargeText = false,
  CircleRole? myRole,
}) async {
  final chatRealtime = realtime ?? _FakeChatRealtimeClient();
  final chat = controller ??
      GroupChatController(
        api,
        () async =>
            (token: 'token', sessionId: 'backend-session', userId: _meId),
        realtime: chatRealtime,
      );
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authControllerProvider.overrideWith((_) => _authenticatedAuth()),
        groupChatControllerProvider(_circleId).overrideWith((_) => chat),
        if (discovery != null)
          chatDiscoveryControllerProvider(_circleId)
              .overrideWith((_) => discovery),
        if (myRole != null)
          circleMembersProvider(_circleId).overrideWith((_) async => [
                CircleMember(
                  userId: _meId,
                  displayName: 'Me',
                  role: myRole,
                  joinedAt: DateTime.utc(2026, 1, 1),
                ),
              ]),
      ],
      child: atLargeText
          // The app's own theme and fonts, so sizes match a real phone.
          ? HalaqatyTestApp(
              brightness: Brightness.light,
              builder: largeText(direction),
              home: const GroupChatScreen(
                circleId: _circleId,
                circleName: _circleName,
              ),
            )
          : MaterialApp(
              home: Directionality(
                textDirection: direction,
                child: GroupChatScreen(
                  circleId: _circleId,
                  circleName: _circleName,
                ),
              ),
            ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
  return chat;
}

/// Locates the editable text of the composer field labeled via Semantics.
Finder _editableWithin(String label) => find.descendant(
      of: find.bySemanticsLabel(label),
      matching: find.byType(EditableText),
    );

/// Records disposal so tests can prove the provider lifecycle releases the
/// per-circle controller when the screen goes away.
class _DisposalTrackingChat extends GroupChatController {
  _DisposalTrackingChat(super.api, super.credentials,
      {required super.realtime});

  bool disposed = false;

  @override
  void dispose() {
    disposed = true;
    super.dispose();
  }
}

CircleResponse _circle() => CircleResponse(
      id: _circleId,
      name: _circleName,
      inviteCode: 'HLQ-7X2K',
      inviteLink: 'https://halaqaty.app/join/HLQ-7X2K',
      createdAt: DateTime.utc(2026, 8, 1),
    );

class _ListCall {
  const _ListCall({this.before});
  final String? before;
}

/// Fake REST boundary: canned pages, captured sends, injectable failures.
class _FakeChatApi extends ChatApiClient {
  _FakeChatApi() : super(Dio());

  final pages = <ChatMessagePage>[];
  final listCalls = <_ListCall>[];
  Object? listFailure;

  /// When set, the next list call waits on this completer (loading state).
  Completer<ChatMessagePage>? pendingPage;

  final sentIdempotencyKeys = <String>[];
  final sentContents = <String>[];
  ChatMessage? nextSendResult;
  Object? sendFailure;
  String? deletedCircleMessageId;

  /// When set, the next send call waits on this completer (in-flight send).
  Completer<ChatMessage>? pendingSend;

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
    final pending = pendingPage;
    if (pending != null) {
      pendingPage = null;
      return pending.future;
    }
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
    final pending = pendingSend;
    if (pending != null) {
      pendingSend = null;
      return pending.future;
    }
    return nextSendResult!;
  }

  @override
  Future<ChatMessage> sendReplyMessage({
    required String token,
    required String sessionId,
    required String circleId,
    required String content,
    required String replyToId,
    required String idempotencyKey,
  }) =>
      sendTextMessage(
        token: token,
        sessionId: sessionId,
        circleId: circleId,
        content: content,
        idempotencyKey: idempotencyKey,
      );

  @override
  Future<void> deleteCircleMessage({
    required String token,
    required String sessionId,
    required String circleId,
    required String messageId,
  }) async {
    deletedCircleMessageId = messageId;
  }
}

/// Fake realtime boundary: the controller subscribes to the broadcast stream.
/// Realtime whose event stream is already complete: subscription teardown
/// finishes synchronously under the fake test clock.
class _EmptyChatRealtime implements ChatRealtimeClient {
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

/// Controller seeded into a terminal state without opening: realtime
/// subscribe/cancel never runs under the fake test clock.
class _SeededChat extends GroupChatController {
  _SeededChat(ChatApiClient api, GroupChatControllerState initialState)
      : super(
          api,
          () async =>
              (token: 'token', sessionId: 'backend-session', userId: _meId),
          realtime: _EmptyChatRealtime(),
        ) {
    state = initialState;
  }

  void loseAccess() => state =
      const GroupChatControllerState(status: GroupChatStatus.accessLost);

  @override
  Future<void> open(String circleId) async {}

  @override
  Future<void> close() async {}
}

class _FakeChatRealtimeClient
    implements ChatRealtimeClient, ChatRealtimePresenceClient {
  final StreamController<ChatRealtimeEvent> _events =
      StreamController<ChatRealtimeEvent>.broadcast(sync: true);

  int circleChatEventsCalls = 0;
  final typing = <bool>[];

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
  Stream<ChatRealtimeEvent> directChatEvents(String peerId,
          {required String token, required String backendSessionId}) =>
      const Stream.empty();

  @override
  Future<void> sendTyping(
      {String? circleId, String? dmPeerId, required bool isTyping}) async {
    typing.add(isTyping);
  }

  @override
  Future<void> dispose() => _events.close();
}

/// Arabic-first labels pinned for the T034 group chat screen; the LTR column
/// mirrors the bilingual pattern of `session_ui_labels.dart`.
class _ChatLabels {
  const _ChatLabels(this.rtl);

  final bool rtl;

  String get loading =>
      rtl ? 'جارٍ تحميل المحادثة...' : 'Loading chat history...';
  String get empty => rtl
      ? 'لا توجد رسائل بعد؛ ابدأ المحادثة'
      : 'No messages yet; start the conversation';
  String get historyError =>
      rtl ? 'تعذر تحميل المحادثة' : 'Could not load chat history';
  String get retry => rtl ? 'إعادة المحاولة' : 'Retry';
  String get loadOlder => rtl ? 'تحميل الرسائل الأقدم' : 'Load older messages';
  String get composerHint => rtl ? 'اكتب رسالة' : 'Write a message';
  String get send => rtl ? 'إرسال' : 'Send';
  String get tooLong => rtl
      ? 'الرسالة طويلة جدًا؛ الحد الأقصى 4000 حرف'
      : 'Message is too long; limit is 4000 characters';
  String get statusPending => rtl ? 'قيد الإرسال' : 'Sending';
  String get statusSent => rtl ? 'أُرسلت' : 'Sent';
  String get statusDelivered => rtl ? 'تم التسليم' : 'Delivered';
  String get statusRead => rtl ? 'تمت القراءة' : 'Read';
  String get memberFallback => rtl ? 'عضو' : 'Member';
  String get sendFailed => rtl ? 'فشل الإرسال' : 'Send failed';
  String get editDraft => rtl ? 'تعديل الرسالة' : 'Edit message';
  String get discardDraft => rtl ? 'تجاهل الرسالة' : 'Discard message';
  String get accessLost => rtl
      ? 'لم تعد لديك صلاحية الوصول إلى هذه المحادثة'
      : 'You no longer have access to this conversation';
  String get back => rtl ? 'رجوع' : 'Back';

  String counter(int length) => '$length/4000';
}

/// In-memory secure storage so terminal drafts persist like production.
class _MemorySecureStorage extends FlutterSecureStorage {
  final values = <String, String>{};

  @override
  Future<String?> read(
          {required String key,
          AppleOptions? iOptions,
          AndroidOptions? aOptions,
          WebOptions? webOptions,
          AppleOptions? mOptions,
          LinuxOptions? lOptions,
          WindowsOptions? wOptions}) async =>
      values[key];

  @override
  Future<void> write(
      {required String key,
      required String? value,
      AppleOptions? iOptions,
      AndroidOptions? aOptions,
      WebOptions? webOptions,
      AppleOptions? mOptions,
      LinuxOptions? lOptions,
      WindowsOptions? wOptions}) async {
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }

  @override
  Future<void> delete(
      {required String key,
      AppleOptions? iOptions,
      AndroidOptions? aOptions,
      WebOptions? webOptions,
      AppleOptions? mOptions,
      LinuxOptions? lOptions,
      WindowsOptions? wOptions}) async {
    values.remove(key);
  }
}

class _SearchApi implements ChatDiscoveryApi {
  bool failedOnce = false;
  Completer<ChatMessagePage>? pending;
  @override
  Future<List<ChatMessage>> listPinnedMessages(
          {required String token,
          required String sessionId,
          required String circleId}) async =>
      [];

  @override
  Future<ChatMessagePage> searchMessages(
      {required String token,
      required String sessionId,
      required String circleId,
      required String query}) async {
    if (query == 'pending') return pending!.future;
    if (query == 'failure' && !failedOnce) {
      failedOnce = true;
      throw const ChatApiException(
          statusCode: 503, code: 'ERR_UNAVAILABLE', message: 'unavailable');
    }
    return _page([_message('search-match', content: 'Matching message')]);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ChatDiscoveryController _discovery(ChatDiscoveryApi api) =>
    ChatDiscoveryController(
        api, () async => (token: 'token', sessionId: 'session', userId: _meId));

/// A server that keeps the pinned messages.
class _PinsApi implements ChatDiscoveryApi {
  _PinsApi(this.pinned);

  List<String> pinned;

  ChatMessage _pinned(String id) =>
      _message(id, pinnedAt: DateTime.utc(2026, 9, 3, 13));

  @override
  Future<List<ChatMessage>> listPinnedMessages(
          {required String token,
          required String sessionId,
          required String circleId}) async =>
      pinned.map(_pinned).toList();

  @override
  Future<ChatMessage> pinMessage(
      {required String token,
      required String sessionId,
      required String circleId,
      required String messageId}) async {
    pinned = [messageId, ...pinned];
    return _pinned(messageId);
  }

  @override
  Future<void> unpinMessage(
      {required String token,
      required String sessionId,
      required String circleId,
      required String messageId}) async {
    pinned = pinned.where((id) => id != messageId).toList();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Pinned messages that never load: the thread shows a failure above it.
class _FailingPinsApi implements ChatDiscoveryApi {
  @override
  Future<List<ChatMessage>> listPinnedMessages(
          {required String token,
          required String sessionId,
          required String circleId}) async =>
      throw StateError('offline');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
