import 'package:flutter/foundation.dart' show ValueListenable;
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_api_client.dart';
import 'package:halaqaty_mobile/features/chat/domain/chat_models.dart';
import 'package:halaqaty_mobile/features/chat/presentation/group_chat_body.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_realtime_client.dart';
import 'package:halaqaty_mobile/features/chat/presentation/group_chat_screen.dart';
import 'package:halaqaty_mobile/features/sessions/application/media_session.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/data/realtime_session_client.dart';
import 'package:halaqaty_mobile/features/sessions/data/session_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room/room_views.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_screen.dart';
import '../../helpers/fake_room_chat.dart';
import '../../helpers/fake_session_media.dart' show FakeMicrophonePermission;
import '../../helpers/stub_auth_notifier.dart';

void main() {
  late FakeRoomChatRealtime chatEvents;
  late FakeRoomChatApi chatApi;

  setUp(() {
    chatEvents = FakeRoomChatRealtime();
    chatApi = FakeRoomChatApi();
  });
  tearDown(() => chatEvents.dispose());

  Future<void> enter(WidgetTester tester,
      {Size size = const Size(390, 844),
      double textScale = 1,
      TextDirection direction = TextDirection.ltr}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(
        chatEvents: chatEvents,
        chatApi: chatApi,
        textScale: textScale,
        direction: direction));
    await tester.tap(find.byKey(const Key('sessionRoomPrimaryAction')));
    await tester.pumpAndSettle();
  }

  final chat = find.byKey(const Key('sessionRoomChat'));
  Future<void> show(WidgetTester tester, Key button) async {
    await tester.tap(find.byKey(button));
    await tester.pumpAndSettle();
  }

  void receive(String id, {String senderId = 'student-9'}) =>
      chatEvents.emit(ChatMessageEvent(
        eventId: 'event-$id',
        message: ChatMessage(
          id: id,
          senderId: senderId,
          circleId: 'circle-1',
          content: 'السلام عليكم',
          type: ChatMessageType.text,
          sentAt: DateTime.utc(2026, 12, 22, 9),
          deliveryStatus: ChatDeliveryStatus.delivered,
        ),
      ));

  testWidgets('chat opens inside the room, with the bar still below it',
      (tester) async {
    await enter(tester);
    expect(find.bySemanticsLabel('Connected. You can listen now.'),
        findsOneWidget);
    await show(tester, const Key('sessionRoomChat'));

    expect(find.byType(GroupChatBody), findsOneWidget);
    expect(find.byType(GroupChatScreen), findsNothing,
        reason: 'no page is pushed over the room');
    expect(find.byKey(const Key('sessionRoomMicrophone')).hitTestable(),
        findsOneWidget);
    expect(
        tester.getSemantics(chat),
        matchesSemantics(
            label: 'Chat',
            isButton: true,
            isSelected: true,
            isEnabled: true,
            hasEnabledState: true,
            hasSelectedState: true,
            hasTapAction: true));

    await show(tester, const Key('roomBackToTurn'));
    expect(find.byType(RoomChatView), findsNothing,
        reason: 'built once, chat stays offstage');
    expect(find.byType(GroupChatBody, skipOffstage: false), findsOneWidget);
  });

  for (final (direction, heard) in [
    (TextDirection.ltr, 'Your microphone is on. Everyone hears you'),
    (TextDirection.rtl, 'ميكروفونك مفتوح، والجميع يسمعك'),
  ]) {
    testWidgets(
        'US4.1: an open microphone keeps saying everyone hears you, in chat '
        'and people (${direction.name})', (tester) async {
      await enter(tester, direction: direction);
      expect(find.text(heard), findsNothing);
      await tester.tap(find.byKey(const Key('sessionRoomMicrophone')));
      await tester.pumpAndSettle();
      expect(find.text(heard).hitTestable(), findsOneWidget);

      for (final view in [
        const Key('sessionRoomChat'),
        const Key('sessionRoomPeople')
      ]) {
        await show(tester, view);
        expect(find.text(heard).hitTestable(), findsOneWidget);
      }
      await tester.tap(find.byKey(const Key('sessionRoomMicrophone')));
      await tester.pumpAndSettle();
      expect(find.text(heard), findsNothing);
    });
  }

  testWidgets('a draft survives a change of view', (tester) async {
    await enter(tester);
    await show(tester, const Key('sessionRoomChat'));
    await tester.enterText(find.byType(TextField), 'مسودة');

    await show(tester, const Key('sessionRoomPeople'));
    await show(tester, const Key('sessionRoomChat'));

    expect(find.text('مسودة'), findsOneWidget);
  });

  testWidgets('a new message shows on the chat button and clears in chat',
      (tester) async {
    final semantics = tester.ensureSemantics();
    await enter(tester);
    receive('own', senderId: 'user-1');
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('New messages')), findsNothing,
        reason: 'their own message is not news');

    receive('new');
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Chat, New messages'), findsOneWidget);
    expect(chatApi.readIds, isEmpty, reason: 'hidden messages are not read');

    await show(tester, const Key('sessionRoomChat'));
    expect(find.bySemanticsLabel(RegExp('New messages')), findsNothing);
    expect(chatApi.readIds, ['new']);

    await show(tester, const Key('sessionRoomChat'));
    receive('later');
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Chat, New messages'), findsOneWidget);
    expect(chatApi.readIds, ['new']);
    semantics.dispose();
  });

  for (final direction in TextDirection.values) {
    testWidgets(
        'with the keyboard open at 320dp and 200% text, the composer and '
        'the bar stay reachable (${direction.name})', (tester) async {
      await enter(tester,
          size: const Size(320, 568), textScale: 2, direction: direction);
      await show(tester, const Key('sessionRoomChat'));
      tester.view.viewInsets =
          FakeViewPadding(bottom: 250 * tester.view.devicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(TextField).hitTestable(), findsOneWidget);
      for (final button in [
        'sessionRoomMicrophone',
        'sessionRoomHand',
        'sessionRoomChat',
        'sessionRoomPeople',
      ]) {
        expect(find.byKey(Key(button)).hitTestable(), findsOneWidget,
            reason: button);
      }
    });
  }
}

Widget _app({
  required FakeRoomChatRealtime chatEvents,
  required FakeRoomChatApi chatApi,
  double textScale = 1,
  TextDirection direction = TextDirection.ltr,
}) =>
    ProviderScope(
      overrides: [
        authControllerProvider.overrideWith((_) => StubAuthNotifier()),
        sessionRoomControllerProvider('session-1').overrideWith(
          (_) => SessionRoomController(
            _SessionApi(),
            () async => (token: 'token', sessionId: 'backend-session'),
            _MediaSession(),
            realtime: _SessionRealtime(),
            microphonePermission: FakeMicrophonePermission(),
          ),
        ),
        ...fakeRoomChatOverrides(realtime: chatEvents, api: chatApi),
      ],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Directionality(
          textDirection: direction,
          child: const SessionRoomScreen(sessionId: 'session-1'),
        ),
      ),
    );

class _SessionApi extends SessionApiClient {
  _SessionApi() : super(Dio());

  @override
  Future<SessionConnection> join({
    required String token,
    required String sessionId,
    required String liveSessionId,
  }) async =>
      SessionConnection(
        session: const SessionModel(
          id: 'session-1',
          circleId: 'circle-1',
          status: 'active',
          mediaMode: 'audio',
          participantCount: 1,
          isLocked: false,
        ),
        mediaConnection: MediaConnection(
          endpoint: 'wss://media.example',
          credential: 'credential',
          expiresAt: DateTime.utc(2026, 9, 12, 12),
        ),
      );

  @override
  Future<List<SessionParticipant>> participants({
    required String token,
    required String sessionId,
    required String liveSessionId,
  }) async =>
      const [];
}

class _MediaSession implements MediaSession {
  @override
  ValueListenable<int> get participantChanges => ValueNotifier(0);

  @override
  bool get wasRemoved => false;

  @override
  bool get isOnOtherDevice => false;
  @override
  final ValueNotifier<bool> microphoneEnabled = ValueNotifier(false);

  @override
  final ValueNotifier<bool> connected = ValueNotifier(false);

  @override
  Future<void> connect(MediaConnection connection) async {}
  @override
  Future<void> disconnect() async {}
  @override
  Future<void> setMicrophoneEnabled(bool enabled) async =>
      microphoneEnabled.value = enabled;
}

class _SessionRealtime implements RealtimeSessionClient {
  final _events = StreamController<RealtimeSessionEvent>.broadcast();

  @override
  Stream<RealtimeSessionEvent> sessionEvents(String liveSessionId,
          {required String token, required String backendSessionId}) =>
      _events.stream;
  @override
  Future<void> raiseHand(String liveSessionId) async {}
  @override
  Future<void> lowerHand(String liveSessionId) async {}
  @override
  Future<void> dispose() => _events.close();
}
