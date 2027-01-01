import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/sessions/application/queue_controller.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/data/realtime_session_client.dart';
import 'package:halaqaty_mobile/features/sessions/domain/session_models.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_presence.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_screen.dart';

import '../../helpers/fake_session_media.dart';
import '../../helpers/fake_session_room.dart';
import '../../helpers/floating_menu.dart';
import '../../helpers/stub_auth_notifier.dart';

const _dialog = Key('lastManagerDialog');
const _stay = Key('lastManagerStay');
const _leaveOnly = Key('lastManagerLeaveOnly');
const _endForEveryone = Key('lastManagerEndForEveryone');
const _endDialog = Key('endSessionDialog');
const _confirmEnd = Key('endSessionConfirm');
const _question = Key('leaveQuestion');
const _questionStay = Key('leaveQuestionStay');
const _questionLeave = Key('leaveQuestionLeave');
const _questionEnd = Key('leaveQuestionEnd');

void main() {
  late FakeRoomApi api;
  late FakeMicrophoneMedia media;
  late FakeRoomRealtime realtime;

  setUp(() {
    api = FakeRoomApi();
    media = FakeMicrophoneMedia();
    realtime = FakeRoomRealtime();
  });

  Future<void> enter(WidgetTester tester,
      {bool isModerator = true,
      TextDirection direction = TextDirection.ltr,
      double textScale = 1,
      QueueController? queue}) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authControllerProvider.overrideWith((_) => StubAuthNotifier()),
        sessionRoomControllerProvider(roomSessionId).overrideWith((_) =>
            fakeRoomController(
                api: api,
                media: media,
                permission: FakeMicrophonePermission(),
                realtime: realtime,
                isModerator: isModerator,
                queue: queue)),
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
        builder: (_) => const SessionRoomScreen(sessionId: roomSessionId))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sessionRoomPrimaryAction')));
    await tester.pumpAndSettle();
  }

  Future<void> goBack(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  Future<void> answer(WidgetTester tester, Key choice) async {
    expect(find.byKey(_question), findsOneWidget);
    await tester.tap(find.byKey(choice));
    await tester.pumpAndSettle();
  }

  /// This person and [students], as the server lists who is present.
  void presentAsLastManager(int students) => api.participantsList = [
        _participant('me', 'teacher'),
        for (var i = 0; i < students; i++) _participant('s-$i', 'student'),
      ];

  Future<void> askToEnd(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('sessionRoomLeave')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('leaveQuestionEnd')));
    await tester.pumpAndSettle();
  }

  void expectInRoom() => expect(find.byType(SessionRoomScreen), findsOneWidget);
  void expectLeft() {
    expect(find.byType(SessionRoomScreen), findsNothing);
    expect(media.isConnected, isFalse);
  }

  group('a menu open in the grading panel', () {
    Future<({QueueController queue, FakeRecitingQueueApi queueApi})>
        openPanelMenu(WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final queueApi = FakeRecitingQueueApi()..gradingRequired = true;
      final queue = QueueController(
        queueApi,
        () async => (token: 'token', sessionId: 'backend-session'),
        realtime: realtime,
        isManager: true,
      );
      addTearDown(queue.dispose);
      await enter(tester, queue: queue);
      await tester.tap(find.byKey(const Key('queueNextStep')));
      await tester.pumpAndSettle();
      final edit = find.byKey(const Key('recitedRangeEdit'));
      await tester.ensureVisible(edit);
      await tester.pumpAndSettle();
      await tester.tap(edit);
      await tester.pumpAndSettle();
      expect(openMenu, findsOneWidget, reason: 'editing opens "To Ayah"');
      return (queue: queue, queueApi: queueApi);
    }

    void expectOnlyMenuClosed() {
      expect(openMenu, findsNothing);
      expect(find.byKey(_dialog), findsNothing);
      expectInRoom();
      expect(media.isConnected, isTrue);
      expect(api.departures, isEmpty);
    }

    testWidgets('takes Back while another manager is present', (tester) async {
      await openPanelMenu(tester);
      await goBack(tester);
      expectOnlyMenuClosed();

      await goBack(tester);
      await answer(tester, _questionLeave);
      expectLeft();
    });

    testWidgets('takes Back from the last manager', (tester) async {
      presentAsLastManager(3);
      await openPanelMenu(tester);
      await goBack(tester);
      expectOnlyMenuClosed();

      await goBack(tester);
      expect(find.byKey(_dialog), findsOneWidget);
    });

    testWidgets('takes Back while the server is unreachable', (tester) async {
      api.leaveError = Exception('offline');
      await openPanelMenu(tester);
      await goBack(tester);
      expectOnlyMenuClosed();

      await goBack(tester);
      await answer(tester, _questionLeave);
      expectLeft();
    });

    testWidgets('gives Back to the room once its turn is gone', (tester) async {
      final room = await openPanelMenu(tester);
      room.queueApi.entryStatus = 'skipped';
      await room.queue.connect(roomSessionId, listenRealtime: false);
      await tester.pumpAndSettle();
      expect(openMenu, findsNothing);

      await goBack(tester);
      await answer(tester, _questionLeave);
      expectLeft();
    });

    testWidgets('closes with Escape wherever the focus is', (tester) async {
      await openPanelMenu(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expectOnlyMenuClosed();

      await tester.showKeyboard(find.byType(TextField));
      await openMenuField(tester, 'To Ayah');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expectOnlyMenuClosed();
    });

    testWidgets('gives way to a menu opened by a screen reader',
        (tester) async {
      final semantics = tester.ensureSemantics();
      await openPanelMenu(tester);
      tester.semantics.tap(find.semantics.byLabel('From Ayah'));
      await tester.pumpAndSettle();

      expect(openMenu, findsOneWidget);
      expect(tester.getSemantics(find.bySemanticsLabel('To Ayah')),
          isSemantics(isExpanded: false));
      expect(tester.getSemantics(find.bySemanticsLabel('From Ayah')),
          isSemantics(isExpanded: true));
      await goBack(tester);
      expectOnlyMenuClosed();
      semantics.dispose();
    });
  });

  for (final isModerator in [false, true]) {
    final who = isModerator ? 'a manager' : 'a student';
    testWidgets('$who who stays changes nothing', (tester) async {
      await enter(tester, isModerator: isModerator);
      for (final leave in [
        () => tester.tap(find.byKey(const Key('sessionRoomLeave'))),
        () => tester.binding.handlePopRoute(),
      ]) {
        await leave();
        await tester.pumpAndSettle();
        await answer(tester, _questionStay);
        expectInRoom();
        expect(media.isConnected, isTrue);
      }
      expect(api.departures, isEmpty);
    });
  }

  testWidgets('a student is asked once, then leaves and the server is told',
      (tester) async {
    await enter(tester, isModerator: false);
    await goBack(tester);
    expect(find.text('Leave the session'), findsOneWidget);
    expect(find.byKey(_questionEnd), findsNothing);
    await answer(tester, _questionLeave);

    expectLeft();
    expect(api.departures, [false]);
  });

  testWidgets('a manager leaves after one question while another is present',
      (tester) async {
    api.participantsList = [
      _participant('me', 'teacher'),
      _participant('teacher-2', 'supervisor'),
      _participant('s-1', 'student'),
    ];
    await enter(tester);
    await goBack(tester);
    expect(find.text('Leave only'), findsOneWidget);
    await answer(tester, _questionLeave);

    expect(find.byKey(_dialog), findsNothing);
    expectLeft();
    expect(api.departures, [true, false]);
  });

  testWidgets('a manager who became the last one meanwhile is asked again',
      (tester) async {
    api
      ..participantsList = [
        _participant('me', 'teacher'),
        _participant('teacher-2', 'teacher'),
      ]
      ..othersWithoutManager = 2;
    await enter(tester);
    await goBack(tester);
    await answer(tester, _questionLeave);

    expect(find.byKey(_dialog), findsOneWidget);
    expect(find.textContaining('2 students are still present'), findsOneWidget);
    expectInRoom();
  });

  testWidgets('a manager can end the session from the leave question',
      (tester) async {
    await enter(tester);
    await goBack(tester);
    await answer(tester, _questionEnd);
    expect(find.byKey(_endDialog), findsOneWidget);
    await tester.tap(find.byKey(_confirmEnd));
    await tester.pumpAndSettle();

    expect(api.ends, 1);
    expect(find.text('Session ended'), findsOneWidget);
    expect(api.departures, isEmpty);
  });

  testWidgets('the last manager can stay, then leave only', (tester) async {
    presentAsLastManager(3);
    await enter(tester);

    await goBack(tester);
    expect(find.byKey(_question), findsNothing);
    expect(find.textContaining('3 students are still present'), findsOneWidget);
    await tester.tap(find.byKey(_stay));
    await tester.pumpAndSettle();
    expectInRoom();
    expect(media.isConnected, isTrue);
    expect(api.departures, isEmpty, reason: 'staying tells the server nothing');

    await goBack(tester);
    await tester.tap(find.byKey(_leaveOnly));
    await tester.pumpAndSettle();
    expectLeft();
    expect(api.ends, 0);
    expect(api.departures, [false]);
  });

  testWidgets('a leave request while the question is open shares its answer',
      (tester) async {
    await enter(tester, isModerator: false);
    final room = tester.element(find.byKey(const Key('sessionRoomLeave')));
    final first = SessionRoomPresence.requestLeave(room);
    await tester.pumpAndSettle();
    final second = SessionRoomPresence.requestLeave(room);
    await tester.pumpAndSettle();
    expect(find.byKey(_question), findsOneWidget);

    await answer(tester, _questionStay);
    expect(await first, isFalse);
    expect(await second, isFalse);
    expectInRoom();
  });

  testWidgets('a room that closes while the people are read asks nothing',
      (tester) async {
    await enter(tester);
    presentAsLastManager(1);
    final people = api.participantsGate = Completer<void>();
    await tester.tap(find.byKey(const Key('sessionRoomLeave')));
    await tester.pump();

    // What a changed sign-in does to the room.
    ProviderScope.containerOf(tester.element(find.byType(SessionRoomScreen)))
        .invalidate(sessionRoomControllerProvider(roomSessionId));
    people.complete();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('lastManagerDialog')), findsNothing);
    expect(find.byKey(_question), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a notice about this session keeps the room, any other asks',
      (tester) async {
    await enter(tester, isModerator: false);
    final leave = ProviderScope.containerOf(
            tester.element(find.byType(SessionRoomScreen)))
        .read(leaveLiveRoomProvider);

    expect(await leave(aboutSessionId: roomSessionId), isFalse);
    await tester.pumpAndSettle();
    expect(find.byKey(_question), findsNothing);
    expectInRoom();

    final other = leave(aboutSessionId: 'another-session');
    await tester.pumpAndSettle();
    await answer(tester, _questionLeave);
    expect(await other, isTrue);
    expectLeft();
  });

  testWidgets('no question before joining', (tester) async {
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
          navigatorKey: navigator, home: const Scaffold(body: Text('Circle'))),
    ));
    unawaited(navigator.currentState!.push(MaterialPageRoute<void>(
        builder: (_) => const SessionRoomScreen(sessionId: roomSessionId))));
    await tester.pumpAndSettle();
    await goBack(tester);

    expect(find.byKey(_question), findsNothing);
    expect(find.text('Circle'), findsOneWidget);
  });

  for (final direction in TextDirection.values) {
    testWidgets(
        'the last manager reaches the microphone over the question '
        '(${direction.name})', (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      presentAsLastManager(3);
      await enter(tester, direction: direction, textScale: 2);
      await goBack(tester);

      final microphone = find.descendant(
          of: find.byKey(_dialog),
          matching: find.byKey(const Key('sessionRoomMicrophone')));
      await tester.tap(microphone);
      await tester.pumpAndSettle();
      expect(media.microphoneEnabled.value, isTrue);
      expect(tester.takeException(), isNull);

      await tester.ensureVisible(find.byKey(_stay));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(_stay));
      await tester.pumpAndSettle();
      expectInRoom();
    });
  }

  testWidgets('the last manager ends the session for everyone', (tester) async {
    presentAsLastManager(0);
    await enter(tester);

    await goBack(tester);
    expect(find.textContaining('No students are present now'), findsOneWidget);
    await tester.tap(find.byKey(_endForEveryone));
    await tester.pumpAndSettle();

    expect(api.ends, 1);
    expect(find.text('Session ended'), findsOneWidget);
    expect(media.isConnected, isFalse);
    await goBack(tester);
    expectLeft();
  });

  testWidgets('a failed ending is shown and leaving still works',
      (tester) async {
    presentAsLastManager(1);
    api.endError = Exception('offline');
    await enter(tester);

    await goBack(tester);
    expect(find.textContaining('1 student is still present'), findsOneWidget);
    await tester.tap(find.byKey(_endForEveryone));
    await tester.pumpAndSettle();
    expectInRoom();
    expect(find.text('Action failed'), findsOneWidget);

    await goBack(tester);
    await tester.tap(find.byKey(_leaveOnly));
    await tester.pumpAndSettle();
    expectLeft();
  });

  testWidgets('an unreachable server never blocks leaving', (tester) async {
    api.leaveError = Exception('offline');
    await enter(tester);
    await goBack(tester);
    await answer(tester, _questionLeave);

    expectLeft();
  });

  testWidgets('a silent server delays leaving for a short time only',
      (tester) async {
    api.leaveGate = Completer<void>();
    await enter(tester);
    await goBack(tester);
    await tester.tap(find.byKey(_questionLeave));
    await tester.pump();
    await tester.pump();
    expectInRoom();
    expect(find.byKey(const Key('sessionRoomDeparting')), findsOneWidget);

    await tester.pump(SessionRoomController.departureWait);
    await tester.pumpAndSettle();
    expectLeft();
  });

  testWidgets(
      'Back while the server answers waits for it, then pops one screen',
      (tester) async {
    api.leaveGate = Completer<void>();
    await enter(tester);
    await goBack(tester);
    await tester.tap(find.byKey(_questionLeave));
    // Past the question's closing animation, still short of the wait limit.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(_question), findsNothing);
    api.leaveGate!.complete();
    await tester.pumpAndSettle();

    expect(find.byKey(_dialog), findsNothing);
    expectLeft();
    expect(find.text('Circle'), findsOneWidget);
  });

  testWidgets('the Leave button asks the last manager too', (tester) async {
    presentAsLastManager(2);
    await enter(tester);
    await realtime.drop();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('sessionRoomLeave')));
    await tester.pumpAndSettle();
    expect(find.byKey(_dialog), findsOneWidget);
    await tester.tap(find.byKey(_leaveOnly));
    await tester.pumpAndSettle();
    expect(media.isConnected, isFalse);
    expect(api.departures.last, isFalse);
  });

  testWidgets('audio lost during the check shows only if the manager stays',
      (tester) async {
    api
      ..othersWithoutManager = 2
      ..leaveGate = Completer<void>();
    await enter(tester);
    await goBack(tester);
    await tester.tap(find.byKey(_questionLeave));
    await tester.pump();

    await media.disconnect();
    await tester.pump();
    expect(find.text('Reconnecting...'), findsNothing);
    api.leaveGate!.complete();
    await tester.pumpAndSettle();

    expect(find.byKey(_dialog), findsOneWidget);
    expect(find.text('Reconnecting...'), findsOneWidget);
  });

  testWidgets('leaving names the teacher or supervisor who stays',
      (tester) async {
    api.participantsList = [
      _participant('me', 'teacher'),
      _participant('gone', 'teacher', isPresent: false),
      _participant('other', 'supervisor'),
    ];
    await enter(tester);
    await tester.tap(find.byKey(const Key('sessionRoomLeave')));
    await tester.pumpAndSettle();
    expect(find.text('The circle continues with other'), findsOneWidget);
  });

  group('ending the session', () {
    for (final (direction, title, message) in [
      (
        TextDirection.ltr,
        'End the session for everyone?',
        '2 students are still present. Nobody can come back to it.'
      ),
      (
        TextDirection.rtl,
        'إنهاء الجلسة للجميع؟',
        'ما زال طالبان حاضرين. لن يستطيع أحد الرجوع إليها.'
      ),
    ]) {
      testWidgets('asks first and counts present students in $direction',
          (tester) async {
        api.participantsList = [
          _participant('teacher-2', 'teacher'),
          _participant('student-1', 'student'),
          _participant('student-2', 'student'),
          _participant('student-3', 'student', isPresent: false),
        ];
        await enter(tester, direction: direction);
        await askToEnd(tester);

        expect(find.text(title), findsOneWidget);
        expect(find.text(message), findsOneWidget);
        expect(api.ends, 0);

        await tester.tap(find.byKey(const Key('endSessionCancel')));
        await tester.pumpAndSettle();
        expect(find.byKey(_endDialog), findsNothing);
        expect(api.ends, 0);
        expectInRoom();
      });
    }

    testWidgets('ends once confirmed, with no second question', (tester) async {
      api.othersWithoutManager = 3;
      await enter(tester);
      await askToEnd(tester);
      await tester.tap(find.byKey(_confirmEnd));
      await tester.pumpAndSettle();

      expect(api.ends, 1);
      expect(find.byKey(_endDialog), findsNothing);
      expect(find.byKey(_dialog), findsNothing);
      expect(find.text('Session ended'), findsOneWidget);
    });

    testWidgets('the question closes when the session ends another way',
        (tester) async {
      await enter(tester);
      await askToEnd(tester);
      realtime.emit(const SessionEndedEvent(sessionId: roomSessionId));
      await tester.pumpAndSettle();
      expect(find.byKey(_endDialog), findsNothing);
      expect(api.ends, 0);
    });
  });

  testWidgets('audio lost during a failed ending is shown', (tester) async {
    api
      ..endError = Exception('offline')
      ..endGate = Completer<void>();
    await enter(tester);
    await askToEnd(tester);
    await tester.tap(find.byKey(_confirmEnd));
    await tester.pump();

    await media.disconnect();
    await tester.pump();
    expect(find.text('Reconnecting...'), findsNothing);
    api.endGate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Reconnecting...'), findsOneWidget);
  });

  testWidgets('coming back does not wait forever for a silent departure',
      (tester) async {
    final room = fakeRoomController(
        api: api,
        media: media,
        permission: FakeMicrophonePermission(),
        realtime: realtime);
    addTearDown(room.dispose);
    unawaited(room.join(roomSessionId));
    await tester.pump();
    api.leaveGate = Completer<void>();
    unawaited(room.leave());
    unawaited(room.join(roomSessionId));
    await tester.pump();
    expect(media.connections, 1);

    await tester.pump(SessionRoomController.departureWait);
    await tester.pump();
    expect(media.connections, 2);
  });

  testWidgets('tapping Leave twice asks once, and ending still works',
      (tester) async {
    api
      ..othersWithoutManager = 2
      ..leaveGate = Completer<void>();
    await enter(tester);
    await realtime.drop();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('sessionRoomLeave')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_questionLeave));
    await tester.pump();
    await tester.tap(find.byKey(const Key('sessionRoomLeave')),
        warnIfMissed: false);
    await tester.pump();
    expect(api.departures, [true]);
    api.leaveGate!.complete();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_endForEveryone));
    await tester.pumpAndSettle();

    expect(api.ends, 1);
    expect(find.text('Session ended'), findsOneWidget);
  });

  testWidgets('Back while reconnecting still asks the last manager',
      (tester) async {
    presentAsLastManager(2);
    await enter(tester);
    await realtime.drop(offline: true);
    await outlastRealtimeRetries(tester);
    realtime.offline = false;
    await tester.pumpAndSettle();
    api.joinGate = Completer<void>();
    await tester.tap(find.byKey(const Key('sessionRoomRetry')));
    await tester.pump();

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(_dialog), findsOneWidget);
    await tester.tap(find.byKey(_leaveOnly));
    await tester.pump();
    api.joinGate!.complete();
    await tester.pumpAndSettle();
    expectLeft();
  });

  testWidgets('the question closes when the session ends meanwhile',
      (tester) async {
    presentAsLastManager(2);
    await enter(tester);
    await goBack(tester);
    expect(find.byKey(_dialog), findsOneWidget);

    realtime.emit(const SessionEndedEvent(
        sessionId: roomSessionId, endReason: 'duration_limit'));
    await tester.pumpAndSettle();
    expect(find.byKey(_dialog), findsNothing);
    expect(find.text('Session ended'), findsOneWidget);
  });

  testWidgets('everyone sees an ending and can leave without a question',
      (tester) async {
    api.othersWithoutManager = 2;
    await enter(tester);
    realtime.emit(const SessionEndedEvent(
        sessionId: roomSessionId, endReason: 'idle_timeout'));
    await tester.pumpAndSettle();

    expect(find.text('Session ended'), findsOneWidget);
    await goBack(tester);
    expectLeft();
    expect(api.departures, isEmpty);
  });

  testWidgets('someone offline during the ending sees it on Retry',
      (tester) async {
    await enter(tester, isModerator: false);
    await realtime.drop(offline: true);
    await outlastRealtimeRetries(tester);
    realtime.offline = false;
    await tester.pumpAndSettle();
    api.joinError = FakeRoomApi.conflict();

    // Still running: the conflict means something else, such as a lock.
    await tester.tap(find.byKey(const Key('sessionRoomRetry')));
    await tester.pumpAndSettle();
    expect(find.text('Reconnecting...'), findsOneWidget);

    api.listedStatus = 'ended';
    await tester.tap(find.byKey(const Key('sessionRoomRetry')));
    await tester.pumpAndSettle();
    expect(find.text('Session ended'), findsOneWidget);
    expect(media.isConnected, isFalse);
  });

  for (final direction in TextDirection.values) {
    testWidgets('the question stays usable with large text (${direction.name})',
        (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      presentAsLastManager(12);
      await enter(tester, direction: direction, textScale: 2);
      await goBack(tester);

      expect(
          find.textContaining(direction == TextDirection.rtl
              ? 'ما زال 12 طالبًا حاضرين'
              : '12 students are still present'),
          findsOneWidget);
      for (final key in [_stay, _leaveOnly, _endForEveryone]) {
        await tester.ensureVisible(find.byKey(key));
        expect(find.byKey(key).hitTestable(), findsOneWidget);
        expect(
            tester.getSize(find.byKey(key)).height, greaterThanOrEqualTo(48));
      }
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(_leaveOnly));
      await tester.pumpAndSettle();
      expectLeft();
    });
  }
}

SessionParticipant _participant(String id, String role,
        {bool isPresent = true}) =>
    SessionParticipant.fromJson({
      'user_id': id,
      'display_name': id,
      'role': role,
      'is_currently_present': isPresent,
    });
