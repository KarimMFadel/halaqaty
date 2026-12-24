import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/audio/live_room_service.dart';
import 'package:halaqaty_mobile/core/audio/voice_gate.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/application/media_session_provider.dart';
import 'package:halaqaty_mobile/features/sessions/application/microphone_disclosure.dart';
import 'package:halaqaty_mobile/features/sessions/application/microphone_permission.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/data/realtime_session_client.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_screen.dart';

import '../../helpers/fake_room_chat.dart';
import '../../helpers/fake_session_media.dart';
import '../../helpers/fake_session_room.dart';
import '../../helpers/stub_auth_notifier.dart';

const _notice = Key('microphoneDisclosure');
const _agree = Key('microphoneDisclosureAgree');
const _notNow = Key('microphoneDisclosureNotNow');
const _microphone = Key('sessionRoomMicrophone');

/// F-001 FR-076: what the microphone does is said before its first use in a
/// live room.
void main() {
  late FakeMicrophoneMedia media;
  late FakeMicrophonePermission permission;
  late FakeLiveRoomService service;
  late FakeRoomRealtime realtime;
  late GlobalKey<NavigatorState> navigator;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    media = FakeMicrophoneMedia();
    permission = FakeMicrophonePermission();
    service = FakeLiveRoomService();
    realtime = FakeRoomRealtime();
    navigator = GlobalKey<NavigatorState>();
  });

  Future<void> enter(
    WidgetTester tester, {
    TextDirection direction = TextDirection.rtl,
    Brightness brightness = Brightness.light,
    double textScale = 1,
    String userId = 'me',
  }) async {
    await tester.pumpWidget(ProviderScope(
      key: UniqueKey(),
      overrides: [
        ...fakeRoomChatOverrides(),
        voiceGateProvider.overrideWithValue(VoiceGate()),
        authControllerProvider.overrideWith((_) => StubAuthNotifier()),
        sessionRoomControllerProvider(roomSessionId).overrideWith((_) =>
            fakeRoomController(
                api: FakeRoomApi(),
                media: media,
                permission: permission,
                realtime: realtime,
                service: service,
                disclosure: MicrophoneDisclosure(
                    const FlutterSecureStorage(), userId))),
      ],
      child: MaterialApp(
        navigatorKey: navigator,
        theme: brightness == Brightness.light
            ? halaqatyLightTheme()
            : halaqatyDarkTheme(),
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

  Future<void> tap(WidgetTester tester, Key key) async {
    await tester.ensureVisible(find.byKey(key));
    await tester.pump();
    await tester.tap(find.byKey(key));
    await tester.pumpAndSettle();
  }

  testWidgets('entering to listen shows nothing', (tester) async {
    await enter(tester);
    expect(find.byKey(_notice), findsNothing);
  });

  testWidgets('it comes before the phone asks, and agreeing opens it once',
      (tester) async {
    await enter(tester);
    await tap(tester, _microphone);
    expect(find.byKey(_notice), findsOneWidget);
    expect(find.text('سيسمعك من في الجلسة'), findsOneWidget);
    expect(find.textContaining('والهاتف مقفل'), findsOneWidget);
    expect(find.textContaining('لا يسجل حلقتي الجلسة'), findsOneWidget);
    expect(permission.requests, 0);
    expect(media.microphoneCommands, isEmpty);

    await tap(tester, _agree);
    expect(find.byKey(_notice), findsNothing);
    expect(permission.requests, 1);
    expect(media.microphoneCommands, [true]);

    await tap(tester, _microphone);
    await tap(tester, _microphone);
    expect(find.byKey(_notice), findsNothing);
    expect(media.microphoneCommands, [true, false, true]);
  });

  for (final back in [false, true]) {
    testWidgets(
        '${back ? 'Back' : 'Not now'} leaves them listening, and the next '
        'press asks again', (tester) async {
      await enter(tester);
      await tap(tester, _microphone);
      if (back) {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      } else {
        await tap(tester, _notNow);
      }
      expect(find.byKey(_notice), findsNothing);
      expect(find.byType(SessionRoomScreen), findsOneWidget);
      expect(media.connected.value, isTrue);
      expect(permission.requests, 0);

      await tap(tester, _microphone);
      expect(find.byKey(_notice), findsOneWidget);
    });
  }

  testWidgets('the phone remembers it for this account only', (tester) async {
    await enter(tester);
    await tap(tester, _microphone);
    await tap(tester, _agree);

    media = FakeMicrophoneMedia();
    realtime = FakeRoomRealtime();
    navigator = GlobalKey<NavigatorState>();
    await enter(tester);
    await tap(tester, _microphone);
    expect(find.byKey(_notice), findsNothing);
    expect(media.microphoneCommands, [true]);

    media = FakeMicrophoneMedia();
    realtime = FakeRoomRealtime();
    navigator = GlobalKey<NavigatorState>();
    await enter(tester, userId: 'someone-else');
    await tap(tester, _microphone);
    expect(find.byKey(_notice), findsOneWidget);
    expect(media.microphoneCommands, isEmpty);
  });

  testWidgets('a request to speak and the notification ask first too',
      (tester) async {
    await enter(tester);
    realtime.emit(speakRequest('ask-1', role: CircleRole.teacher));
    await tester.pump();
    await tester.tap(find.byKey(const Key('speakRequestOpenMicrophone')));
    await tester.pumpAndSettle();
    expect(find.byKey(_notice), findsOneWidget);
    await tap(tester, _notNow);

    service.press(LiveRoomCommand.open, sessionId: roomSessionId);
    await tester.pumpAndSettle();
    expect(find.byKey(_notice), findsOneWidget);
    // A second press on the notification does not stack another.
    service.press(LiveRoomCommand.open, sessionId: roomSessionId);
    await tester.pumpAndSettle();
    expect(find.byKey(_notice), findsOneWidget);
    expect(media.microphoneCommands, isEmpty);

    tester.takeAnnouncements();
    await tap(tester, _agree);
    expect(media.microphoneCommands, [true]);
    expect(tester.takeAnnouncements().map((a) => a.message),
        ['ميكروفونك مفتوح، والجميع يسمعك']);
  });

  testWidgets('over another dialog it still says what came of it',
      (tester) async {
    await enter(tester);
    unawaited(showDialog<void>(
        context: navigator.currentContext!,
        builder: (_) => const AlertDialog(content: Text('Another dialog'))));
    await tester.pumpAndSettle();
    service.press(LiveRoomCommand.open, sessionId: roomSessionId);
    await tester.pumpAndSettle();
    expect(find.byKey(_notice), findsOneWidget);

    await tap(tester, _agree);
    expect(find.text('Another dialog'), findsOneWidget);
    expect(find.byKey(const Key('noticePressResult')), findsOneWidget);
    expect(media.microphoneCommands, [true]);
    await tester.pump(const Duration(seconds: 8));
  });

  testWidgets('after a refusal it comes again before the phone asks again',
      (tester) async {
    await enter(tester);
    permission.access = MicrophoneAccess.denied;
    await tap(tester, _microphone);
    await tap(tester, _agree);
    expect(permission.requests, 1);

    await tap(tester, _microphone);
    expect(find.byKey(_notice), findsOneWidget);
    expect(permission.requests, 1);
  });

  test("the app's own room asks before the first use", () async {
    final container = ProviderContainer(overrides: [
      authControllerProvider.overrideWith((_) => StubAuthNotifier()),
      mediaSessionProvider.overrideWithValue(media),
      microphonePermissionProvider.overrideWithValue(permission),
    ]);
    addTearDown(container.dispose);
    final provider = sessionRoomControllerProvider(roomSessionId);
    container.listen(provider, (_, __) {});
    final room = container.read(provider.notifier);
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    room.state = room.state
        .copyWith(status: SessionRoomStatus.connected, isAudioLive: true);

    await room.openMicrophone();

    expect(container.read(provider).asksMicrophoneDisclosure, isTrue);
    expect(permission.requests, 0);
  });

  testWidgets('it goes away when the session ends', (tester) async {
    await enter(tester);
    await tap(tester, _microphone);
    realtime.emit(const SessionEndedEvent(sessionId: roomSessionId));
    await tester.pumpAndSettle();
    expect(find.byKey(_notice), findsNothing);
    expect(media.microphoneCommands, isEmpty);
  });

  for (final direction in TextDirection.values) {
    for (final brightness in Brightness.values) {
      testWidgets(
          'fits 320 dp at 200% text (${direction.name}, ${brightness.name})',
          (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await enter(tester,
            direction: direction, brightness: brightness, textScale: 2);
        await tap(tester, _microphone);
        expect(tester.takeException(), isNull);
        await tap(tester, _agree);
        expect(media.microphoneCommands, [true]);
      });
    }
  }
}
