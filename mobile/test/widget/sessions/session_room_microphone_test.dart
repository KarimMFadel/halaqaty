import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/audio/voice_gate.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/group_chat_controller.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_api_client.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_realtime_client.dart';
import 'package:halaqaty_mobile/features/chat/presentation/group_chat_body.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/application/microphone_permission.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/data/realtime_session_client.dart';
import 'package:halaqaty_mobile/features/sessions/data/session_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room/room_views.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_screen.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

import '../../helpers/fake_session_media.dart';
import '../../helpers/fake_session_room.dart';
import '../../helpers/small_phone.dart';
import '../../helpers/stub_auth_notifier.dart';
import '../../helpers/fake_room_chat.dart';

const _microphone = Key('sessionRoomMicrophone');
const _banner = Key('speakRequestBanner');
const _openFromBanner = Key('speakRequestOpenMicrophone');
const _dismissBanner = Key('speakRequestDismiss');
const _closedSnackBar = Key('sessionMicrophoneClosedSnackBar');

void main() {
  late _Room room;
  setUp(() => room = _Room());

  testWidgets('enters with the microphone off and toggles it (Arabic)',
      (tester) async {
    await room.enter(tester, direction: TextDirection.rtl);

    expect(
        find.widgetWithText(OutlinedButton, 'فتح الميكروفون'), findsOneWidget);
    expect(find.bySemanticsLabel('تم الاتصال. يمكنك الاستماع الآن.'),
        findsOneWidget);
    expect(room.permission.requests, 0);
    expect(tester.getSize(find.byKey(_microphone)).height,
        greaterThanOrEqualTo(48));

    await tester.tap(find.byKey(_microphone));
    await tester.pumpAndSettle();
    expect(
        find.widgetWithText(FilledButton, 'إغلاق الميكروفون'), findsOneWidget);

    await tester.tap(find.byKey(_microphone));
    await tester.pumpAndSettle();
    expect(find.text('فتح الميكروفون'), findsOneWidget);
    expect(room.media.microphoneCommands, [true, false]);
  });

  testWidgets('is disabled while the change is pending (English)',
      (tester) async {
    await room.enter(tester);
    room.media.microphoneGate = Completer<void>();

    await tester.tap(find.text('Turn on mic'));
    await tester.pump();
    expect(tester.widget<ButtonStyleButton>(find.byKey(_microphone)).onPressed,
        isNull);

    room.media.microphoneGate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Turn off mic'), findsOneWidget);
  });

  testWidgets('a manager mute turns the button off and is announced',
      (tester) async {
    final semantics = tester.ensureSemantics();
    await room.enter(tester);
    await tester.tap(find.byKey(_microphone));
    await tester.pumpAndSettle();

    room.media.microphoneEnabled.value = false;
    await tester.pumpAndSettle();

    expect(find.text('Turn on mic'), findsOneWidget);
    expect(
        tester.getSemantics(
            find.text('Your microphone was muted. You can turn it on again.')),
        isSemantics(isLiveRegion: true));
    semantics.dispose();
  });

  testWidgets('a denied permission explains and keeps listening',
      (tester) async {
    room.permission.access = MicrophoneAccess.denied;
    await room.enter(tester);

    await tester.tap(find.byKey(_microphone));
    await tester.pumpAndSettle();

    expect(
        find.text('Microphone access was not allowed. You can still listen.'),
        findsOneWidget);
    expect(find.text('Open settings'), findsNothing);
    expect(find.bySemanticsLabel('Connected. You can listen now.'),
        findsOneWidget);
  });

  testWidgets('a permanently denied permission opens the settings',
      (tester) async {
    room.permission.access = MicrophoneAccess.permanentlyDenied;
    await room.enter(tester, direction: TextDirection.rtl);

    await tester.tap(find.byKey(_microphone));
    await tester.pumpAndSettle();
    expect(find.textContaining('اسمح به من إعدادات الهاتف'), findsOneWidget);
    await tester.tap(find.text('فتح الإعدادات'));

    expect(room.permission.settingsOpened, 1);
  });

  testWidgets('stays usable on the error screen when only the socket drops',
      (tester) async {
    await room.enter(tester);
    await tester.tap(find.byKey(_microphone));
    await tester.pumpAndSettle();

    await room.realtime.drop(offline: true);
    await outlastRealtimeRetries(tester);
    await tester.pumpAndSettle();
    expect(find.text('Connection was interrupted'), findsOneWidget);
    expect(find.text('Turn off mic'), findsOneWidget);

    await tester.tap(find.byKey(_microphone));
    await tester.pumpAndSettle();
    expect(room.media.microphoneEnabled.value, isFalse);
  });

  group('F-020 T033/T036: voice messages and the microphone', () {
    /// Starts a voice message the way chat does, and returns its hold.
    Future<VoiceToken?> startVoice(WidgetTester tester) async {
      VoiceToken? token;
      unawaited(room.voice.acquire().then((held) => token = held));
      await tester.pumpAndSettle();
      return token;
    }

    for (final direction in TextDirection.values) {
      testWidgets(
          'closes first, says why, stays shut, and never reopens by itself '
          '(${direction.name})', (tester) async {
        final rtl = direction == TextDirection.rtl;
        await room.enterWithMicrophoneOn(tester, direction: direction);

        final token = await startVoice(tester);
        expect(token, isNotNull, reason: 'granted once confirmed closed');
        expect(room.media.microphoneCommands, [true, false]);
        expect(
            find.text(SessionUiLabels.microphoneNotice(
                MicrophoneNotice.voiceMessage, rtl)),
            findsOneWidget);

        // A teacher asking to speak cannot open it meanwhile.
        await tester.tap(find.byKey(_microphone), warnIfMissed: false);
        await tester.pumpAndSettle();
        expect(room.media.microphoneEnabled.value, isFalse);

        token!.release();
        await tester.pumpAndSettle();
        expect(room.media.microphoneCommands, [true, false]);
        expect(
            find.text(SessionUiLabels.microphoneNotice(
                MicrophoneNotice.voiceMessage, rtl)),
            findsNothing);

        await tester.tap(find.byKey(_microphone));
        await tester.pumpAndSettle();
        expect(room.media.microphoneEnabled.value, isTrue,
            reason: 'their own tap opens it again');
      });
    }

    testWidgets(
        'a voice message with the microphone off keeps it shut, '
        'and says why', (tester) async {
      await room.enter(tester);
      final token = await startVoice(tester);
      expect(room.media.microphoneCommands, isEmpty);
      expect(
          find.text(SessionUiLabels.microphoneNotice(
              MicrophoneNotice.voiceMessage, false)),
          findsOneWidget);
      await tester.tap(find.byKey(_microphone), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(room.permission.requests, 0, reason: 'opening is blocked');
      token!.release();
    });

    testWidgets('after the session ends, voice messages no longer touch it',
        (tester) async {
      await room.enterWithMicrophoneOn(tester);
      await tester.tap(find.byKey(const Key('sessionRoomLeave')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('leaveQuestionLeave')));
      await tester.pumpAndSettle();
      final commands = [...room.media.microphoneCommands];

      final token = await startVoice(tester);
      expect(token, isNotNull);
      expect(room.media.microphoneCommands, commands);
      token!.release();
      expect(room.voice.isBusy, isFalse);
    });
  });

  group('leaving or covering the room', () {
    testWidgets('Back disconnects media', (tester) async {
      await room.enterWithMicrophoneOn(tester);

      await tester.tap(find.byKey(const Key('sessionRoomLeave')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('leaveQuestionLeave')));
      await tester.pumpAndSettle();

      expect(find.byType(SessionRoomScreen), findsNothing);
      expect(room.media.isConnected, isFalse);
    });

    testWidgets('replacing the whole stack disconnects media', (tester) async {
      await room.enterWithMicrophoneOn(tester);

      unawaited(room.navigator.currentState!
          .pushAndRemoveUntil(_page('Notifications'), (_) => false));
      await tester.pumpAndSettle();

      expect(room.media.isConnected, isFalse);
    });

    testWidgets('any full-screen route closes the microphone and says so',
        (tester) async {
      await room.enterWithMicrophoneOn(tester);

      unawaited(room.navigator.currentState!.push(_page('Other')));
      await tester.pumpAndSettle();

      expect(room.media.microphoneEnabled.value, isFalse);
      expect(room.media.isConnected, isTrue);
      expect(find.byKey(_closedSnackBar), findsOneWidget);
    });

    testWidgets('switching to another tab closes the microphone',
        (tester) async {
      final branches = [
        for (final path in ['/circles', '/profile'])
          StatefulShellBranch(routes: [
            GoRoute(path: path, builder: (_, __) => const Scaffold()),
          ]),
      ];
      late StatefulNavigationShell shell;
      final router = GoRouter(initialLocation: '/circles', routes: [
        StatefulShellRoute.indexedStack(
            builder: (_, __, navigationShell) =>
                Scaffold(body: shell = navigationShell),
            branches: branches),
      ]);
      addTearDown(router.dispose);
      await room.pumpRouter(tester, router);
      unawaited(branches.first.navigatorKey.currentState!.push(
          MaterialPageRoute<void>(
              builder: (_) =>
                  const SessionRoomScreen(sessionId: roomSessionId))));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('sessionRoomPrimaryAction')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(_microphone));
      await tester.pumpAndSettle();
      expect(room.media.microphoneEnabled.value, isTrue);

      shell.goBranch(1);
      await tester.pumpAndSettle();

      expect(room.media.microphoneEnabled.value, isFalse);
      expect(find.byKey(_closedSnackBar), findsOneWidget);
    });

    testWidgets('locking the phone keeps the microphone open (FR-017a)',
        (tester) async {
      await room.enterWithMicrophoneOn(tester);
      expect(room.service.shownMicrophoneOpen, isTrue);

      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pumpAndSettle();

      expect(room.media.microphoneCommands, [true]);
      expect(room.media.isConnected, isTrue);
      expect(find.byKey(_closedSnackBar), findsNothing);
    });

    testWidgets('a phone that cannot keep the microphone closes it when hidden',
        (tester) async {
      room.service.keepsMicrophone = false;
      await room.enter(tester);
      await tester.tap(find.byKey(_microphone));
      await tester.pumpAndSettle();

      // A permission prompt only makes the app inactive.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      expect(room.media.microphoneCommands, [true]);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      expect(room.media.microphoneCommands, [true, false]);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(find.byKey(_closedSnackBar), findsOneWidget);
      expect(room.media.isConnected, isTrue);
    });

    testWidgets('a dialog keeps the microphone, whose button still shows',
        (tester) async {
      await room.enterWithMicrophoneOn(tester);

      unawaited(showDialog<void>(
          context: tester.element(find.byKey(_microphone)),
          builder: (_) => const AlertDialog(title: Text('Grade'))));
      await tester.pumpAndSettle();

      expect(find.text('Grade'), findsOneWidget);
      expect(room.media.microphoneEnabled.value, isTrue);
    });

    testWidgets('chat and people keep the microphone open (F-020 FR-016)',
        (tester) async {
      await room.enterWithMicrophoneOn(tester, direction: TextDirection.rtl);

      for (final view in ['المحادثة', 'المشاركون']) {
        await tester.tap(find.text(view));
        await tester.pumpAndSettle();
        expect(room.media.microphoneEnabled.value, isTrue);
        expect(find.byKey(_closedSnackBar), findsNothing);
        expect(find.byKey(_microphone).hitTestable(), findsOneWidget);
      }
    });

    testWidgets('session end disconnects media and removes the button',
        (tester) async {
      await room.enterWithMicrophoneOn(tester);

      room.realtime.emit(const SessionEndedEvent(sessionId: roomSessionId));
      await tester.pumpAndSettle();

      expect(room.media.isConnected, isFalse);
      expect(find.byKey(_microphone), findsNothing);
      expect(find.text('Session ended'), findsOneWidget);
    });
  });

  group('request to speak banner', () {
    for (final (direction, role, text, open, dismiss) in [
      (
        TextDirection.rtl,
        CircleRole.teacher,
        'المعلم يطلب منك التحدث',
        'فتح الميكروفون',
        'ليس الآن'
      ),
      (
        TextDirection.rtl,
        CircleRole.supervisor,
        'المشرف يطلب منك التحدث',
        'فتح الميكروفون',
        'ليس الآن'
      ),
      (
        TextDirection.ltr,
        CircleRole.teacher,
        'The teacher is asking you to speak',
        'Turn on microphone',
        'Not now'
      ),
      (
        TextDirection.ltr,
        CircleRole.supervisor,
        'The supervisor is asking you to speak',
        'Turn on microphone',
        'Not now'
      ),
    ]) {
      testWidgets('names the ${role.name} and can be dismissed ($direction)',
          (tester) async {
        final semantics = tester.ensureSemantics();
        await room.enter(tester, direction: direction);
        room.realtime.emit(speakRequest('event-1', role: role));
        await tester.pump();

        expect(tester.getSemantics(find.text(text)),
            isSemantics(isLiveRegion: true));
        expect(_inBanner(find.text(open)), findsOneWidget);
        expect(room.media.microphoneCommands, isEmpty);

        await tester.tap(find.text(dismiss));
        await tester.pumpAndSettle();
        expect(find.byKey(_banner), findsNothing);
        expect(room.media.microphoneCommands, isEmpty);
        semantics.dispose();
      });
    }

    testWidgets('opens the microphone and leaves its button uncovered',
        (tester) async {
      await room.enter(tester);
      room.realtime.emit(speakRequest('event-1'));
      await tester.pump();
      expect(
          tester
              .getRect(find.byKey(_banner))
              .overlaps(tester.getRect(find.byKey(_microphone))),
          isFalse);

      await tester.tap(find.byKey(_openFromBanner));
      await tester.pumpAndSettle();

      expect(room.media.microphoneEnabled.value, isTrue);
      expect(find.byKey(_banner), findsNothing);
      expect(find.text('Turn off mic'), findsOneWidget);
    });

    testWidgets('only informs when the microphone is already on',
        (tester) async {
      await room.enterWithMicrophoneOn(tester);
      room.realtime.emit(speakRequest('event-1'));
      await tester.pump();

      expect(
          find.text('The teacher is asking you to speak. '
              'Your microphone is on.'),
          findsOneWidget);
      expect(find.byKey(_openFromBanner), findsNothing);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.byKey(_banner), findsNothing);
      expect(room.media.microphoneEnabled.value, isTrue);
    });

    testWidgets('closes by itself after 20 seconds', (tester) async {
      await room.enter(tester);
      room.realtime.emit(speakRequest('event-1'));
      await tester.pump(const Duration(seconds: 19));
      expect(find.byKey(_banner), findsOneWidget);

      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.byKey(_banner), findsNothing);
    });

    testWidgets('pulses softly, and is still when motion is reduced',
        (tester) async {
      double scale() => tester
          .widget<ScaleTransition>(
              _inBanner(find.byType(ScaleTransition)).first)
          .scale
          .value;
      await room.enter(tester);
      room.realtime.emit(speakRequest('event-1'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(scale(), lessThan(1));

      room = _Room();
      await room.enter(tester, disableAnimations: true);
      room.realtime.emit(speakRequest('event-1'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(scale(), 1);
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('over chat, it opens the microphone and chat stays',
        (tester) async {
      await room.enter(tester);
      await tester.tap(find.text('Chat'));
      await tester.pumpAndSettle();
      room.realtime.emit(speakRequest('event-1'));
      await tester.pump();
      expect(find.byKey(_banner), findsOneWidget);

      await tester.tap(find.byKey(_openFromBanner));
      await tester.pumpAndSettle();

      expect(find.byType(GroupChatBody), findsOneWidget);
      expect(find.text('Turn off mic'), findsOneWidget);
      expect(room.media.microphoneEnabled.value, isTrue);
    });

    testWidgets('is announced once when the person moves to chat',
        (tester) async {
      final semantics = tester.ensureSemantics();
      await room.enter(tester, disableAnimations: true);
      room.realtime.emit(speakRequest('event-1'));
      await tester.pumpAndSettle();

      final banner = tester.element(find.byKey(_banner));
      await tester.tap(find.text('Chat'));
      await tester.pumpAndSettle();

      // The same banner stays, so a screen reader hears it once.
      expect(tester.element(find.byKey(_banner)), same(banner));
      semantics.dispose();
    });
  });

  group('asking someone to speak', () {
    testWidgets('names the person, reports it as sent, and skips oneself',
        (tester) async {
      final semantics = tester.ensureSemantics();
      await room.enter(tester, isModerator: true);

      await _openMenu(tester, 'student-1');
      expect(find.bySemanticsLabel('Ask Omar to speak'), findsOneWidget);
      expect(find.bySemanticsLabel('Remove Omar'), findsOneWidget);
      await tester.tap(find.text('Ask to speak'));
      await tester.pumpAndSettle();
      expect(room.api.speakRequests, ['student-1']);
      expect(find.text('Request sent'), findsOneWidget);
      expect(find.bySemanticsLabel('Mute Omar'), findsOneWidget);

      await _openMenu(tester, 'student-1');
      expect(find.text('Ask to speak'), findsNothing);
      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle();

      // Nobody removes or asks themselves (sample).
      expect(find.byKey(const Key('participantMenu-me')), findsNothing);
      semantics.dispose();
    });

    testWidgets('students have no manager actions', (tester) async {
      await room.enter(tester);

      expect(find.byType(PopupMenuButton<VoidCallback>), findsNothing);
    });
  });

  for (final direction in TextDirection.values) {
    testWidgets('room and banner fit 320dp at 200% text (${direction.name})',
        (tester) async {
      await useSmallPhone(tester);
      final rtl = direction == TextDirection.rtl;
      room.permission.access = MicrophoneAccess.permanentlyDenied;
      // Still animations, or settling would outlast the banner's 20 seconds.
      await room.enter(tester,
          direction: direction,
          textScale: 2,
          isModerator: true,
          disableAnimations: true);

      await _openMenu(tester, 'student-1');
      await tapReachable(
          tester, find.text(rtl ? 'اطلب منه التحدث' : 'Ask to speak'));
      expect(
          find.text(rtl ? 'تم إرسال الطلب' : 'Request sent'), findsOneWidget);

      room.realtime.emit(speakRequest('event-1'));
      await tester.pumpAndSettle();
      await expectReachable(tester, find.byKey(_dismissBanner));
      await tapReachable(tester, find.byKey(_openFromBanner));
      expect(find.byKey(const Key('sessionRoomMicrophoneSettings')),
          findsOneWidget);

      await room.realtime.drop();
      await tester.pumpAndSettle();
      await expectReachable(tester, find.byKey(_microphone));
    });

    testWidgets(
        'banner over the keyboard covers the view, at 320dp and 200% text '
        '(${direction.name})', (tester) async {
      await useSmallPhone(tester);
      await room.enter(tester,
          direction: direction, textScale: 2, disableAnimations: true);
      await openKeyboard(tester);
      room.realtime.emit(speakRequest('event-1', role: CircleRole.supervisor));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      await expectReachable(tester, find.byKey(_dismissBanner));
    });

    testWidgets('banner over chat fits 320dp at 200% text (${direction.name})',
        (tester) async {
      await useSmallPhone(tester);
      await room.enter(tester,
          direction: direction, textScale: 2, disableAnimations: true);
      await tapReachable(tester, find.byKey(const Key('sessionRoomChat')));
      room.realtime.emit(speakRequest('event-1', role: CircleRole.supervisor));
      await tester.pumpAndSettle();

      await expectReachable(tester, find.byType(TextField));
      await expectReachable(tester, find.byKey(_dismissBanner));
      await tapReachable(tester, find.byKey(_openFromBanner));
      expect(find.byType(GroupChatBody), findsOneWidget);
      expect(room.media.microphoneEnabled.value, isTrue);
    });
  }
}

Finder _inBanner(Finder finder) =>
    find.descendant(of: find.byKey(_banner), matching: finder);

MaterialPageRoute<void> _page(String title) => MaterialPageRoute<void>(
    builder: (_) => Scaffold(appBar: AppBar(title: Text(title))));

Future<void> _openMenu(WidgetTester tester, String userId) async {
  if (find.byType(RoomPeopleView).evaluate().isEmpty) {
    await tester.tap(find.byKey(const Key('sessionRoomPeople')));
    await tester.pumpAndSettle();
  }
  final menu = find.byKey(Key('participantMenu-$userId'));
  await tester.ensureVisible(menu);
  await tester.pumpAndSettle();
  await tester.tap(menu);
  await tester.pumpAndSettle();
}

/// A joined room pushed over a first page, like the app does.
class _Room {
  final service = FakeLiveRoomService();
  final media = FakeMicrophoneMedia();
  final permission = FakeMicrophonePermission();
  final voice = VoiceGate();
  final realtime = FakeRoomRealtime();
  final navigator = GlobalKey<NavigatorState>();
  final api = FakeRoomApi()
    ..participantsList = const [
      SessionParticipant(
          userId: 'me',
          displayName: 'Sara',
          role: CircleRole.supervisor,
          isCurrentlyPresent: true),
      SessionParticipant(
          userId: 'student-1',
          displayName: 'Omar',
          role: CircleRole.student,
          isCurrentlyPresent: true),
    ];

  Future<void> enter(
    WidgetTester tester, {
    TextDirection direction = TextDirection.ltr,
    bool isModerator = false,
    bool disableAnimations = false,
    double textScale = 1,
  }) async {
    await tester.pumpWidget(ProviderScope(
      key: UniqueKey(),
      overrides: [
        ...fakeRoomChatOverrides(),
        voiceGateProvider.overrideWithValue(voice),
        authControllerProvider.overrideWith((_) => StubAuthNotifier()),
        sessionRoomControllerProvider(roomSessionId).overrideWith((_) =>
            fakeRoomController(
                api: api,
                media: media,
                permission: permission,
                realtime: realtime,
                service: service,
                isModerator: isModerator)),
        groupChatControllerProvider('circle-1').overrideWith((_) =>
            GroupChatController(
                _EmptyChatApi(),
                () async => (
                      token: 'token',
                      sessionId: 'backend-session',
                      userId: 'me'
                    ),
                realtime: _SilentChatRealtime())),
      ],
      child: MaterialApp(
        theme: halaqatyLightTheme(),
        navigatorKey: navigator,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
              disableAnimations: disableAnimations,
              textScaler: TextScaler.linear(textScale)),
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

  Future<void> pumpRouter(WidgetTester tester, GoRouter router) =>
      tester.pumpWidget(ProviderScope(
        overrides: [
          ...fakeRoomChatOverrides(),
          sessionRoomControllerProvider(roomSessionId).overrideWith((_) =>
              fakeRoomController(
                  api: api,
                  media: media,
                  permission: permission,
                  realtime: realtime)),
        ],
        child: MaterialApp.router(routerConfig: router),
      ));

  Future<void> enterWithMicrophoneOn(WidgetTester tester,
      {TextDirection direction = TextDirection.ltr}) async {
    await enter(tester, direction: direction);
    await tester.tap(find.byKey(_microphone));
    await tester.pumpAndSettle();
    expect(media.microphoneEnabled.value, isTrue);
  }
}

class _EmptyChatApi extends ChatApiClient {
  _EmptyChatApi() : super(Dio());

  @override
  Future<ChatMessagePage> listMessages({
    required String token,
    required String sessionId,
    required String circleId,
    int? limit,
    String? before,
  }) async =>
      const ChatMessagePage(messages: [], hasMore: false);
}

class _SilentChatRealtime implements ChatRealtimeClient {
  final _events = StreamController<ChatRealtimeEvent>.broadcast();

  @override
  Stream<ChatRealtimeEvent> circleChatEvents(String circleId,
          {required String token, required String backendSessionId}) =>
      _events.stream;
  @override
  Future<void> dispose() => _events.close();
}
