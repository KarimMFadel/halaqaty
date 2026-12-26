import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';
import 'package:halaqaty_mobile/features/chat/application/direct_chat_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_moderation_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_presence_controller.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_api_client.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_realtime_client.dart';
import 'package:halaqaty_mobile/features/chat/presentation/direct_chat_screen.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';

import '../../helpers/halaqaty_test_app.dart';
import '../../helpers/small_phone.dart';
import '../../helpers/stub_auth_notifier.dart';

void main() {
  testWidgets('composer emits direct typing start and stop', (tester) async {
    final realtime = _FakeRealtime();
    final controller = DirectChatController(
      _FakeReadyApi(),
      () async => (token: 'token', sessionId: 'session', userId: 'user'),
      realtime: realtime,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((_) => StubAuthNotifier(
                initialState: AuthState(
                  status: AuthStatus.authenticated,
                  sessionId: 'session',
                  user: BackendUser(
                    termsVersion: currentTermsVersion,
                    id: 'user',
                    firebaseUid: 'firebase-user',
                    preferredLanguage: 'en',
                    createdAt: DateTime.utc(2026),
                  ),
                ),
              )),
          directChatControllerProvider('peer').overrideWith((_) => controller),
        ],
        child: const MaterialApp(home: DirectChatScreen(peerId: 'peer')),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'typing');
    await tester.pump();
    await tester.enterText(find.byType(TextField), '');
    await tester.pump();

    expect(realtime.typing, [true, false]);
  });

  for (final rtl in [false, true]) {
    testWidgets('direct composer has a localized accessible label ($rtl)',
        (tester) async {
      final semantics = tester.ensureSemantics();
      final controller = DirectChatController(
        _FakeReadyApi(),
        () async => (token: 'token', sessionId: 'session', userId: 'user'),
      );
      await tester.pumpWidget(ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((_) => StubAuthNotifier(
                initialState: const AuthState(
                    status: AuthStatus.authenticated, sessionId: 'session'),
              )),
          directChatControllerProvider('peer').overrideWith((_) => controller),
        ],
        child: MaterialApp(
          home: Directionality(
            textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
            child: const DirectChatScreen(peerId: 'peer'),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel(rtl ? 'اكتب رسالة' : 'Write a message'),
          findsOneWidget);
      await tester.enterText(find.byType(TextField), 'hello');
      await tester.pump();
      expect(
          tester
              .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.send))
              .onPressed,
          isNotNull);
      semantics.dispose();
    });
  }

  testWidgets('shows safe denial copy in RTL and LTR', (tester) async {
    final controller = DirectChatController(
      _FakeDeniedApi(),
      () async => (token: 'token', sessionId: 'session', userId: 'user'),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((_) => StubAuthNotifier(
                initialState: AuthState(
                  status: AuthStatus.authenticated,
                  sessionId: 'session',
                  user: BackendUser(
                    termsVersion: currentTermsVersion,
                    id: 'user',
                    firebaseUid: 'firebase-user',
                    preferredLanguage: 'en',
                    createdAt: DateTime.utc(2026),
                  ),
                ),
              )),
          directChatControllerProvider('peer').overrideWith((_) => controller),
        ],
        child: const MaterialApp(home: DirectChatScreen(peerId: 'peer')),
      ),
    );
    await tester.pumpAndSettle();

    // Lost access is terminal: honest copy with a safe exit, never a retry
    // loop, and never the raw server code.
    expect(find.text('You no longer have access to this conversation'),
        findsOneWidget);
    expect(find.text('Back'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
    expect(find.textContaining('private'), findsNothing);
  });

  testWidgets('wires the authorized delete action into the direct screen',
      (tester) async {
    final message = ChatMessage(
      id: 'own-message',
      senderId: 'user',
      circleId: null,
      dmPeerId: 'peer',
      content: 'حذفني',
      type: ChatMessageType.text,
      sentAt: DateTime.now().toUtc().subtract(const Duration(minutes: 1)),
      deliveryStatus: ChatDeliveryStatus.delivered,
    );
    final api = _FakeReadyApi(message: message);
    final chat = DirectChatController(
      api,
      () async => (token: 'token', sessionId: 'session', userId: 'user'),
    );
    final moderation = ChatModerationController(
      api,
      () async => (token: 'token', sessionId: 'session', userId: 'user'),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((_) => StubAuthNotifier(
                initialState: AuthState(
                  status: AuthStatus.authenticated,
                  sessionId: 'session',
                  user: BackendUser(
                    termsVersion: currentTermsVersion,
                    id: 'user',
                    firebaseUid: 'firebase-user',
                    preferredLanguage: 'en',
                    createdAt: DateTime.utc(2026),
                  ),
                ),
              )),
          directChatControllerProvider('peer').overrideWith((_) => chat),
          chatModerationControllerProvider.overrideWith((_) => moderation),
        ],
        child: const MaterialApp(home: DirectChatScreen(peerId: 'peer')),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.bySemanticsLabel('Delete message'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Delete message'));
    await tester.pumpAndSettle();

    expect(api.deletedMessageId, 'own-message');
    expect(find.text('Message deleted'), findsOneWidget);
  });

  for (final rtl in [true, false]) {
    testWidgets(
        'T100: direct chat has the media composer and text replies '
        '(${rtl ? 'RTL' : 'LTR'})', (tester) async {
      final message = ChatMessage(
        id: 'peer-message',
        senderId: 'peer',
        circleId: null,
        dmPeerId: 'user',
        content: 'السلام عليكم',
        type: ChatMessageType.text,
        sentAt: DateTime.utc(2026),
        deliveryStatus: ChatDeliveryStatus.delivered,
        senderName: 'Amina',
      );
      final api = _FakeReadyApi(message: message);
      final chat = DirectChatController(
        api,
        () async => (token: 'token', sessionId: 'session', userId: 'user'),
      );
      await tester.pumpWidget(ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((_) => StubAuthNotifier(
                initialState: const AuthState(
                    status: AuthStatus.authenticated, sessionId: 'session'),
              )),
          directChatControllerProvider('peer').overrideWith((_) => chat),
        ],
        child: MaterialApp(
          home: Directionality(
            textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
            child: const DirectChatScreen(peerId: 'peer'),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      // Voice, image and PDF come from the shared media composer.
      expect(find.text(rtl ? 'تسجيل رسالة صوتية' : 'Record voice note'),
          findsOneWidget);
      expect(find.text(rtl ? 'إرفاق' : 'Attach'), findsOneWidget);

      await tester.longPress(find.text('السلام عليكم'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(rtl ? 'رد' : 'Reply'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel(rtl ? 'الرد على Amina' : 'Reply to Amina'),
          findsOneWidget);

      // Cancel clears the target; a second choice is sent as a reply.
      await tester.tap(find.byTooltip(rtl ? 'إلغاء الرد' : 'Cancel reply'));
      await tester.pumpAndSettle();
      expect(chat.state.replyTarget, isNull);
      await tester.longPress(find.text('السلام عليكم'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(rtl ? 'رد' : 'Reply'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'وعليكم السلام');
      await tester.pump();
      await tester.tap(find.byTooltip(rtl ? 'إرسال' : 'Send'));
      await tester.pumpAndSettle();

      expect(api.sentReplies, [('وعليكم السلام', 'peer-message')]);
      expect(api.sentContents, isEmpty);
      expect(chat.state.replyTarget, isNull);
      expect(find.byTooltip(rtl ? 'إلغاء الرد' : 'Cancel reply'), findsNothing);
    });
  }

  for (final direction in TextDirection.values) {
    testWidgets(
        'typing at 200% on a 320 dp phone keeps room for the messages '
        '(${direction.name})', (tester) async {
      await useSmallPhone(tester);
      final chat = DirectChatController(
        _FakeReadyApi(
          message: ChatMessage(
            id: 'peer-message',
            senderId: 'peer',
            circleId: null,
            dmPeerId: 'user',
            content: 'السلام عليكم',
            type: ChatMessageType.text,
            sentAt: DateTime.utc(2026),
            deliveryStatus: ChatDeliveryStatus.delivered,
            senderName: 'Amina',
          ),
        ),
        () async => (token: 'token', sessionId: 'session', userId: 'user'),
      );
      await tester.pumpWidget(ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((_) => StubAuthNotifier(
                initialState: const AuthState(
                    status: AuthStatus.authenticated, sessionId: 'session'),
              )),
          directChatControllerProvider('peer').overrideWith((_) => chat),
        ],
        child: HalaqatyTestApp(
          brightness: Brightness.light,
          builder: largeText(direction),
          home: const DirectChatScreen(peerId: 'peer'),
        ),
      ));
      await tester.pumpAndSettle();
      final rtl = direction == TextDirection.rtl;
      expect(find.byTooltip(rtl ? 'إرفاق' : 'Attach'), findsOneWidget);

      await tester.showKeyboard(find.byType(TextField));
      await openKeyboard(tester);
      await tester.enterText(find.byType(TextField), 'سلام ' * 60);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final list = find.ancestor(
          of: find.text('السلام عليكم'), matching: find.byType(ListView));
      expect(tester.getSize(list).height, greaterThanOrEqualTo(110),
          reason: 'the messages shrink to a line while typing');
      expect(find.text('السلام عليكم').hitTestable(), findsOneWidget);
      final field = tester.getRect(find.byType(TextField));
      expect(field.bottom, lessThanOrEqualTo(640 - 280));
      expect(field.height, lessThanOrEqualTo(120),
          reason: 'a long draft scrolls inside the composer');
      expect(
          find.byTooltip(rtl ? 'إرسال' : 'Send').hitTestable(), findsOneWidget);
    });
  }

  testWidgets('T100: the media bar stays while the keyboard is open',
      (tester) async {
    final chat = DirectChatController(
      _FakeReadyApi(),
      () async => (token: 'token', sessionId: 'session', userId: 'user'),
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authControllerProvider.overrideWith((_) => StubAuthNotifier(
              initialState: const AuthState(
                  status: AuthStatus.authenticated, sessionId: 'session'),
            )),
        directChatControllerProvider('peer').overrideWith((_) => chat),
      ],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(viewInsets: const EdgeInsets.only(bottom: 200)),
          child: child!,
        ),
        home: const DirectChatScreen(peerId: 'peer'),
      ),
    ));
    await tester.pumpAndSettle();
    // Hiding it would drop an upload or a recorded note in progress.
    expect(find.text('Attach'), findsOneWidget);
  });

  testWidgets('load failure keeps a retry path', (tester) async {
    final controller = DirectChatController(
      _FakeFlakyApi(),
      () async => (token: 'token', sessionId: 'session', userId: 'user'),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((_) => StubAuthNotifier(
                initialState: AuthState(
                  status: AuthStatus.authenticated,
                  sessionId: 'session',
                  user: BackendUser(
                    termsVersion: currentTermsVersion,
                    id: 'user',
                    firebaseUid: 'firebase-user',
                    preferredLanguage: 'en',
                    createdAt: DateTime.utc(2026),
                  ),
                ),
              )),
          directChatControllerProvider('peer').overrideWith((_) => controller),
        ],
        child: const MaterialApp(home: DirectChatScreen(peerId: 'peer')),
      ),
    );
    await tester.pumpAndSettle();

    expect(controller.state.status, DirectChatStatus.error);
    expect(find.text('Could not load chat history'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.textContaining('socket reset'), findsNothing);

    // The retry path re-opens the conversation and recovers to ready.
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(controller.state.status, DirectChatStatus.ready);
  });

  testWidgets('empty conversation shows guidance and keeps the composer',
      (tester) async {
    final controller = DirectChatController(
      _FakeReadyApi(),
      () async => (token: 'token', sessionId: 'session', userId: 'user'),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((_) => StubAuthNotifier(
                initialState: AuthState(
                  status: AuthStatus.authenticated,
                  sessionId: 'session',
                  user: BackendUser(
                    termsVersion: currentTermsVersion,
                    id: 'user',
                    firebaseUid: 'firebase-user',
                    preferredLanguage: 'en',
                    createdAt: DateTime.utc(2026),
                  ),
                ),
              )),
          directChatControllerProvider('peer').overrideWith((_) => controller),
        ],
        child: const MaterialApp(home: DirectChatScreen(peerId: 'peer')),
      ),
    );
    await tester.pumpAndSettle();

    expect(
        find.text('No messages yet; start the conversation'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets(
      'send stays disabled for an empty draft and a rejected send announces '
      'the failure', (tester) async {
    final semantics = tester.ensureSemantics();
    final api = _FakeReadyApi()..sendFailure = StateError('offline');
    final controller = DirectChatController(
      api,
      () async => (token: 'token', sessionId: 'session', userId: 'user'),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((_) => StubAuthNotifier(
                initialState: AuthState(
                  status: AuthStatus.authenticated,
                  sessionId: 'session',
                  user: BackendUser(
                    termsVersion: currentTermsVersion,
                    id: 'user',
                    firebaseUid: 'firebase-user',
                    preferredLanguage: 'en',
                    createdAt: DateTime.utc(2026),
                  ),
                ),
              )),
          directChatControllerProvider('peer').overrideWith((_) => controller),
        ],
        child: const MaterialApp(home: DirectChatScreen(peerId: 'peer')),
      ),
    );
    await tester.pumpAndSettle();

    IconButton sendButton() =>
        tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.send));

    // Empty drafts cannot be sent at all.
    expect(sendButton().onPressed, isNull);

    await tester.enterText(find.byType(TextField), 'مرحبا');
    await tester.pump();
    expect(sendButton().onPressed, isNotNull);

    // A rejected send keeps the draft and announces the failure in a live
    // region instead of staying silent.
    await tester.tap(find.widgetWithIcon(IconButton, Icons.send));
    await tester.pumpAndSettle();
    expect(api.sentContents, isEmpty);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller?.text,
      'مرحبا',
    );
    expect(find.text('Action failed'), findsOneWidget);
    expect(
      tester
          .getSemantics(find.text('Action failed'))
          .flagsCollection
          .isLiveRegion,
      isTrue,
    );
    semantics.dispose();
  });

  testWidgets('direct send preserves a draft edited while waiting',
      (tester) async {
    final api = _FakeReadyApi()..sendBarrier = Completer<void>();
    final controller = DirectChatController(
      api,
      () async => (token: 'token', sessionId: 'session', userId: 'user'),
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authControllerProvider.overrideWith((_) => StubAuthNotifier(
              initialState: const AuthState(
                  status: AuthStatus.authenticated, sessionId: 'session'),
            )),
        directChatControllerProvider('peer').overrideWith((_) => controller),
      ],
      child: const MaterialApp(home: DirectChatScreen(peerId: 'peer')),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'first');
    await tester.pump();
    await tester.tap(find.widgetWithIcon(IconButton, Icons.send));
    await tester.pump();
    expect(
        tester
            .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.send))
            .onPressed,
        isNull);
    await tester.tap(find.widgetWithIcon(IconButton, Icons.send),
        warnIfMissed: false);
    await tester.pump();
    expect(api.sentContents, ['first']);
    await tester.enterText(find.byType(TextField), 'next draft');
    await tester.pump();
    api.sendBarrier!.complete();
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'next draft');
  });

  testWidgets('a message turns to read as soon as the peer reads it',
      (tester) async {
    final api = _FakeReadyApi(
      message: ChatMessage(
        id: 'mine',
        senderId: 'user',
        circleId: null,
        dmPeerId: 'peer',
        content: 'hello',
        type: ChatMessageType.text,
        sentAt: DateTime.utc(2026),
        deliveryStatus: ChatDeliveryStatus.delivered,
      ),
    );
    Future<({String token, String sessionId, String userId})>
        credentials() async =>
            (token: 'token', sessionId: 'session', userId: 'user');
    final presence = ChatPresenceController(api, credentials);
    addTearDown(presence.dispose);
    final controller =
        DirectChatController(api, credentials, presence: presence);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authControllerProvider.overrideWith((_) => StubAuthNotifier(
              initialState: AuthState(
                status: AuthStatus.authenticated,
                sessionId: 'session',
                user: BackendUser(
                  id: 'user',
                  firebaseUid: 'firebase-user',
                  preferredLanguage: 'en',
                  createdAt: DateTime.utc(2026),
                ),
              ),
            )),
        directChatControllerProvider('peer').overrideWith((_) => controller),
      ],
      child: const MaterialApp(home: DirectChatScreen(peerId: 'peer')),
    ));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.done_all), findsOneWidget);

    controller.handleRealtimeEvent(ChatMessageReadEvent(
      eventId: 'read',
      messageIds: ['mine'],
      readerId: 'peer',
      readAt: DateTime.utc(2026, 1, 1, 1),
    ));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.visibility), findsOneWidget);
    expect(find.byIcon(Icons.done_all), findsNothing);
  });

  testWidgets('successful direct send stops typing', (tester) async {
    final realtime = _FakeRealtime();
    final controller = DirectChatController(
      _FakeReadyApi(),
      () async => (token: 'token', sessionId: 'session', userId: 'user'),
      realtime: realtime,
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authControllerProvider.overrideWith((_) => StubAuthNotifier(
              initialState: const AuthState(
                  status: AuthStatus.authenticated, sessionId: 'session'),
            )),
        directChatControllerProvider('peer').overrideWith((_) => controller),
      ],
      child: const MaterialApp(home: DirectChatScreen(peerId: 'peer')),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'hello');
    await tester.pump();
    await tester.tap(find.widgetWithIcon(IconButton, Icons.send));
    await tester.pumpAndSettle();
    expect(realtime.typing, [true, false]);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty);
  });
}

class _FakeFlakyApi extends ChatApiClient {
  _FakeFlakyApi() : super(Dio());

  var calls = 0;

  @override
  Future<ChatMessagePage> listDirectMessages({
    required String token,
    required String sessionId,
    required String userId,
    int? limit,
    String? before,
  }) async {
    calls++;
    if (calls == 1) throw StateError('socket reset');
    return ChatMessagePage(messages: const [], hasMore: false);
  }
}

class _FakeReadyApi extends ChatApiClient implements ChatModerationApi {
  _FakeReadyApi({this.message}) : super(Dio());

  final ChatMessage? message;
  String? deletedMessageId;
  Object? sendFailure;
  Completer<void>? sendBarrier;
  final sentContents = <String>[];

  @override
  Future<ChatMessage> sendDirectTextMessage({
    required String token,
    required String sessionId,
    required String userId,
    required String content,
    required String idempotencyKey,
  }) async {
    if (sendFailure != null) throw sendFailure!;
    sentContents.add(content);
    await sendBarrier?.future;
    return ChatMessage(
      id: 'sent-${sentContents.length}',
      senderId: 'user',
      circleId: null,
      dmPeerId: userId,
      content: content,
      type: ChatMessageType.text,
      sentAt: DateTime.utc(2026),
      deliveryStatus: ChatDeliveryStatus.sent,
    );
  }

  @override
  Future<ChatMessagePage> listDirectMessages({
    required String token,
    required String sessionId,
    required String userId,
    int? limit,
    String? before,
  }) async =>
      ChatMessagePage(
          messages: [if (message != null) message!], hasMore: false);

  final sentReplies = <(String, String)>[];

  @override
  Future<ChatMessage> sendDirectReplyMessage({
    required String token,
    required String sessionId,
    required String userId,
    required String content,
    required String replyToId,
    required String idempotencyKey,
  }) async {
    sentReplies.add((content, replyToId));
    return ChatMessage(
      id: 'reply-${sentReplies.length}',
      senderId: 'user',
      circleId: null,
      dmPeerId: userId,
      content: content,
      type: ChatMessageType.text,
      sentAt: DateTime.utc(2026, 1, 2),
      deliveryStatus: ChatDeliveryStatus.delivered,
      replyToId: replyToId,
    );
  }

  @override
  Future<void> deleteDirectMessage({
    required String token,
    required String sessionId,
    required String userId,
    required String messageId,
  }) async {
    deletedMessageId = messageId;
  }

  @override
  Future<void> deleteCircleMessage({
    required String token,
    required String sessionId,
    required String circleId,
    required String messageId,
  }) async {}
}

class _FakeRealtime implements ChatRealtimePresenceClient {
  final typing = <bool>[];

  @override
  Stream<ChatRealtimeEvent> directChatEvents(String peerId,
          {required String token, required String backendSessionId}) =>
      const Stream.empty();

  @override
  Future<void> sendTyping(
      {String? circleId, String? dmPeerId, required bool isTyping}) async {
    typing.add(isTyping);
  }
}

class _FakeDeniedApi extends ChatApiClient {
  _FakeDeniedApi() : super(Dio());

  @override
  Future<ChatMessagePage> listDirectMessages({
    required String token,
    required String sessionId,
    required String userId,
    int? limit,
    String? before,
  }) async =>
      throw const ChatApiException(
          statusCode: 403, code: 'ERR_FORBIDDEN', message: 'private');
}
