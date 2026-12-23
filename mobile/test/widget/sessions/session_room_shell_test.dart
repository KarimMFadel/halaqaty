import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/data/realtime_session_client.dart';
import 'package:halaqaty_mobile/features/sessions/domain/session_models.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_screen.dart';

import '../../helpers/fake_session_media.dart';
import '../../helpers/fake_session_room.dart';
import '../../helpers/stub_auth_notifier.dart';

/// The room's frame (F-020 T006 to T008): a header that says where the person
/// is, a page for each state outside the room, and controls at the bottom that
/// nothing covers.
void main() {
  late FakeRoomApi api;
  late FakeMicrophoneMedia media;
  late FakeRoomRealtime realtime;
  const microphone = Key('sessionRoomMicrophone');

  setUp(() {
    api = FakeRoomApi()
      ..participantsList = [
        _participant('me', 'student'),
        _participant('t', 'teacher')
      ];
    media = FakeMicrophoneMedia();
    realtime = FakeRoomRealtime();
  });

  Future<void> enter(WidgetTester tester,
      {TextDirection direction = TextDirection.ltr,
      double textScale = 1,
      bool join = true,
      bool canStart = false}) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authControllerProvider.overrideWith((_) => StubAuthNotifier()),
        sessionRoomControllerProvider(roomSessionId).overrideWith((_) =>
            fakeRoomController(
                api: api,
                media: media,
                permission: FakeMicrophonePermission(),
                realtime: realtime)),
      ],
      child: MaterialApp(
        navigatorKey: navigator,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: Directionality(textDirection: direction, child: child!),
        ),
        home: const Scaffold(body: Text('Circle')),
      ),
    ));
    unawaited(navigator.currentState!.push(MaterialPageRoute<void>(
        builder: (_) => SessionRoomScreen(
            sessionId: roomSessionId,
            circleName: 'Fajr circle',
            canStart: canStart))));
    await tester.pumpAndSettle();
    if (!join) return;
    await tester.tap(find.byKey(const Key('sessionRoomPrimaryAction')));
    await tester.pumpAndSettle();
  }

  for (final (direction, live, locked) in [
    (TextDirection.ltr, 'Live · 2 present', 'Session locked'),
    (TextDirection.rtl, 'مباشر · 2 حاضرون', 'الجلسة مقفلة'),
  ]) {
    testWidgets(
        'the header names the circle, the people, and the lock '
        '(${direction.name})', (tester) async {
      await enter(tester, direction: direction);

      expect(find.text('Fajr circle'), findsOneWidget);
      expect(find.text(live), findsOneWidget);
      const lock = Key('sessionRoomHeaderLocked');
      expect(find.byKey(lock), findsNothing);

      realtime
          .emit(const LockChangedEvent(sessionId: roomSessionId, locked: true));
      await tester.pump();
      expect(tester.widget<Icon>(find.byKey(lock)).semanticLabel, locked);
      expect(find.byType(BackButton), findsNothing,
          reason: 'Leave is the only way out of an open room');

      // T043a: the room follows each change another manager makes.
      realtime.emit(
          const LockChangedEvent(sessionId: roomSessionId, locked: false));
      await tester.pump();
      expect(find.byKey(lock), findsNothing);
      realtime
          .emit(const LockChangedEvent(sessionId: roomSessionId, locked: true));
      await tester.pump();
      expect(find.byKey(lock), findsOneWidget);
    });
  }

  testWidgets('a participant row without an identity is never acted on',
      (tester) async {
    api.participantsList = [
      ...api.participantsList,
      SessionParticipant.fromJson(const {
        'user_id': null,
        'display_name': null,
        'role': 'student',
        'is_currently_present': true,
      }),
    ];
    await enter(tester);

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('participantMenu-null')), findsNothing);
    expect(find.text('Deleted user'), findsNothing);
  });

  testWidgets('the people count follows arrivals', (tester) async {
    await enter(tester);
    api.participantsList = [
      ...api.participantsList,
      _participant('s2', 'student'),
    ];
    media.participantChanges.value++;
    media.participantChanges.value++;
    await tester.pump(SessionRoomController.participantRefreshDelay);
    await tester.pumpAndSettle();

    expect(find.text('Live · 3 present'), findsOneWidget);
  });

  for (final (direction, heading) in [
    (TextDirection.ltr, 'This session has not reached its start time yet'),
    (TextDirection.rtl, 'لم يحن موعد هذه الجلسة بعد'),
  ]) {
    testWidgets(
        'a start before the planned time says so, without Retry '
        '(${direction.name})', (tester) async {
      final request = RequestOptions(path: '/sessions/$roomSessionId/start');
      api.joinError = DioException.badResponse(
          statusCode: 409,
          requestOptions: request,
          response: Response(requestOptions: request, statusCode: 409, data: {
            'error': {
              'code': 'ERR_SESSION_TOO_EARLY',
              'message': 'ERR_SESSION_TOO_EARLY'
            }
          }));
      await enter(tester, direction: direction, canStart: true);

      expect(api.starts, 1);
      expect(find.text(heading), findsOneWidget);
      expect(find.byKey(const Key('sessionRoomRetry')), findsNothing);
      expect(tester.takeException(), isNull);

      // Once the time comes, a new start leaves the too-early page behind.
      final container =
          ProviderScope.containerOf(tester.element(find.text(heading)));
      api.joinError = null;
      await container
          .read(sessionRoomControllerProvider(roomSessionId).notifier)
          .start(roomSessionId);
      await tester.pumpAndSettle();
      expect(
          container
              .read(sessionRoomControllerProvider(roomSessionId))
              .isTooEarly,
          isFalse);
      expect(find.text(heading), findsNothing);
    });
  }

  testWidgets('a removed person is told so and leaves without a question',
      (tester) async {
    await enter(tester);
    await media.remove();
    await tester.pumpAndSettle();

    expect(find.text('You were removed from the session'), findsOneWidget);
    expect(find.byKey(const Key('sessionRoomRetry')), findsNothing);
    await tester.tap(find.byKey(const Key('sessionRoomLeave')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('leaveQuestion')), findsNothing);
    expect(find.text('Circle'), findsOneWidget);
  });

  for (final direction in TextDirection.values) {
    testWidgets(
        'a floating message and the keyboard leave the microphone '
        'in reach at 320dp and 200% text (${direction.name})', (tester) async {
      tester.view
        ..physicalSize = const Size(320, 640)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await enter(tester, direction: direction, textScale: 2);
      expect(find.byKey(microphone).hitTestable(), findsOneWidget);

      ScaffoldMessenger.of(tester.element(find.byKey(microphone))).showSnackBar(
          const SnackBar(
              behavior: SnackBarBehavior.floating, content: Text('Notice')));
      await tester.pumpAndSettle();
      expect(find.text('Notice'), findsOneWidget);
      expect(find.byKey(microphone).hitTestable(), findsOneWidget);
      expect(
          tester.getRect(find.byType(SnackBar)).bottom,
          lessThanOrEqualTo(
              tester.getRect(find.byKey(const Key('sessionRoomBar'))).top));

      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await tester.pumpAndSettle();
      final bar = tester.getRect(find.byKey(microphone));
      expect(bar.bottom, lessThanOrEqualTo(640 - 260));
      expect(find.byKey(microphone).hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final (name, setUpState, heading, hasBack) in [
    ('before entering', (FakeRoomApi _) {}, 'The session is live', true),
    (
      'after a failed entry',
      (FakeRoomApi api) => api.joinError = Exception('offline'),
      'Connection was interrupted',
      true
    ),
  ]) {
    testWidgets('$name the page has no bar and Back asks nothing',
        (tester) async {
      setUpState(api);
      await enter(tester, join: name != 'before entering');

      expect(find.text(heading), findsOneWidget);
      expect(find.byKey(const Key('sessionRoomBar')), findsNothing);
      expect(find.byType(BackButton), hasBack ? findsOneWidget : findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('leaveQuestion')), findsNothing);
      expect(find.text('Circle'), findsOneWidget);
    });
  }
}

SessionParticipant _participant(String id, String role) =>
    SessionParticipant.fromJson({
      'user_id': id,
      'display_name': id,
      'role': role,
      'is_currently_present': true,
    });
