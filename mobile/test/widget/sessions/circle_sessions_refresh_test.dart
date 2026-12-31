import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/application/circle_sessions_controller.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/data/session_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/circle_sessions_section.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_screen.dart';

import '../../helpers/fake_room_chat.dart';
import '../../helpers/fake_session_media.dart';
import '../../helpers/fake_session_room.dart';
import '../../helpers/stub_auth_notifier.dart';

const _tile = Key('circleSession-$roomSessionId');
const _enter = Key('sessionRoomPrimaryAction');

void main() {
  late _SessionServer server;

  setUp(() => server = _SessionServer());

  Future<void> pumpSection(WidgetTester tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        ...fakeRoomChatOverrides(),
        authControllerProvider.overrideWith((_) => StubAuthNotifier()),
        circleSessionsControllerProvider('circle-1')
            .overrideWith((_) => CircleSessionsController(
                  server,
                  () async => (token: 'token', sessionId: 'backend-session'),
                  circleId: 'circle-1',
                )),
        sessionRoomControllerProvider(roomSessionId)
            .overrideWith((_) => fakeRoomController(
                  api: server,
                  media: FakeMicrophoneMedia(),
                  permission: FakeMicrophonePermission(),
                  realtime: FakeRoomRealtime(),
                  isModerator: true,
                )),
      ],
      child: const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CircleSessionsSection(
              circleId: 'circle-1',
              isManager: true,
              isArchived: false,
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Key key) async {
    await tester.tap(find.byKey(key));
    await tester.pumpAndSettle();
  }

  Finder inTile(String text) =>
      find.descendant(of: find.byKey(_tile), matching: find.text(text));

  for (final (opener, listedAtFirst) in [
    (_tile, true),
    (const Key('circleSessionCreate'), false),
  ]) {
    testWidgets(
        'after the teacher starts and leaves, the list shows the session '
        'active and its room offers to join (opened from $opener)',
        (tester) async {
      server.isListed = listedAtFirst;
      await pumpSection(tester);

      await tap(tester, opener);
      expect(find.text('Start session'), findsOneWidget);
      await tap(tester, _enter);
      await tap(tester, const Key('sessionRoomLeave'));
      await tap(tester, const Key('leaveQuestionLeave'));

      expect(find.byType(SessionRoomScreen), findsNothing);
      expect(inTile('Active session'), findsOneWidget);

      await tap(tester, _tile);
      expect(find.text('Join'), findsOneWidget);
      expect(find.text('Start session'), findsNothing);
    });
  }

  testWidgets('after the teacher ends the session, the list shows it ended',
      (tester) async {
    await pumpSection(tester);

    await tap(tester, _tile);
    await tap(tester, _enter);
    await tap(tester, const Key('sessionRoomLeave'));
    await tap(tester, const Key('leaveQuestionEnd'));
    await tap(tester, const Key('endSessionConfirm'));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.byType(SessionRoomScreen), findsNothing);
    expect(inTile('Completed'), findsOneWidget);
  });

  testWidgets('the reloaded list no longer counts the person who left',
      (tester) async {
    await pumpSection(tester);
    await tap(tester, _tile);
    await tap(tester, _enter);

    // The last teacher's departure is sent only after the room has closed.
    server
      ..participantsList = const [
        SessionParticipant(
            userId: 'me',
            displayName: 'Teacher',
            role: CircleRole.teacher,
            isCurrentlyPresent: true),
      ]
      ..leaveGate = Completer<void>();
    await tap(tester, const Key('sessionRoomLeave'));
    await tap(tester, const Key('lastManagerLeaveOnly'));
    server.leaveGate!.complete();
    await tester.pumpAndSettle();

    expect(find.byType(SessionRoomScreen), findsNothing);
    expect(inTile('Active session'), findsOneWidget);
    expect(inTile('0 participants'), findsOneWidget);
  });
}

/// One session whose listed state follows what the room asks for.
class _SessionServer extends FakeRoomApi {
  bool isListed = true;
  String _status = 'scheduled';
  int _present = 0;

  SessionModel get _session => SessionModel(
        id: roomSessionId,
        circleId: 'circle-1',
        status: _status,
        mediaMode: 'audio',
        participantCount: _present,
        isLocked: false,
      );

  @override
  Future<List<SessionModel>> list({
    required String token,
    required String sessionId,
    required String circleId,
  }) async =>
      [if (isListed) _session];

  @override
  Future<SessionModel> create({
    required String token,
    required String sessionId,
    required String circleId,
    required String idempotencyKey,
  }) async {
    isListed = true;
    return _session;
  }

  @override
  Future<SessionConnection> start({
    required String token,
    required String sessionId,
    required String liveSessionId,
  }) {
    _status = 'active';
    _present = 1;
    return super.start(
        token: token, sessionId: sessionId, liveSessionId: liveSessionId);
  }

  @override
  Future<({bool left, int othersPresent})> leave({
    required String token,
    required String sessionId,
    required String liveSessionId,
    bool askIfLastManager = false,
  }) async {
    final departure = await super.leave(
        token: token,
        sessionId: sessionId,
        liveSessionId: liveSessionId,
        askIfLastManager: askIfLastManager);
    if (departure.left) _present = 0;
    return departure;
  }

  @override
  Future<SessionModel> end({
    required String token,
    required String sessionId,
    required String liveSessionId,
  }) {
    _status = 'ended';
    _present = 0;
    return super
        .end(token: token, sessionId: sessionId, liveSessionId: liveSessionId);
  }
}
