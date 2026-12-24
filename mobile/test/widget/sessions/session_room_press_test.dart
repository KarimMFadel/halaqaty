import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/audio/live_room_service.dart';
import 'package:halaqaty_mobile/core/audio/voice_gate.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/sessions/application/microphone_permission.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_presence.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_screen.dart';

import '../../helpers/fake_room_chat.dart';
import '../../helpers/fake_session_media.dart';
import '../../helpers/fake_session_room.dart';
import '../../helpers/stub_auth_notifier.dart';

const _result = Key('noticePressResult');

/// F-020 FR-017a: a press on the session's notification, after the unlock.
void main() {
  late FakeMicrophoneMedia media;
  late FakeMicrophonePermission permission;
  late FakeLiveRoomService service;
  late FakeRoomRealtime realtime;
  late VoiceGate voice;
  late GlobalKey<NavigatorState> navigator;

  setUp(() {
    media = FakeMicrophoneMedia();
    permission = FakeMicrophonePermission();
    service = FakeLiveRoomService();
    realtime = FakeRoomRealtime();
    voice = VoiceGate();
    navigator = GlobalKey<NavigatorState>();
  });

  Future<void> enter(WidgetTester tester,
      {TextDirection direction = TextDirection.rtl,
      double textScale = 1}) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        ...fakeRoomChatOverrides(),
        voiceGateProvider.overrideWithValue(voice),
        authControllerProvider.overrideWith((_) => StubAuthNotifier()),
        sessionRoomControllerProvider(roomSessionId).overrideWith((_) =>
            fakeRoomController(
                api: FakeRoomApi(),
                media: media,
                permission: permission,
                realtime: realtime,
                service: service)),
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

  Future<void> press(WidgetTester tester, LiveRoomCommand command) async {
    service.press(command, sessionId: roomSessionId);
    await tester.pumpAndSettle();
  }

  /// A small dialog over the room, with text being typed in it.
  Future<void> openDialog(WidgetTester tester) async {
    unawaited(showDialog<void>(
        context: navigator.currentContext!,
        builder: (_) => const AlertDialog(content: TextField())));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'half a note');
  }

  /// A full page of the app over the room. [mayClose] is its Back handling.
  Future<void> openPage(WidgetTester tester, {bool mayClose = true}) async {
    unawaited(navigator.currentState!.push(MaterialPageRoute<void>(
        builder: (_) => PopScope(
            canPop: mayClose,
            child: const Scaffold(body: Text('Another page'))))));
    await tester.pumpAndSettle();
  }

  testWidgets('open opens the microphone once, and close closes it',
      (tester) async {
    await enter(tester);
    await press(tester, LiveRoomCommand.open);
    expect(media.microphoneCommands, [true]);
    expect(find.text('ميكروفونك مفتوح، والجميع يسمعك'), findsOneWidget);
    expect(find.byKey(_result), findsNothing);

    await press(tester, LiveRoomCommand.close);
    expect(media.microphoneCommands, [true, false]);
    expect(
        find.descendant(
            of: find.byKey(_result), matching: find.text('تم إغلاق ميكروفونك')),
        findsOneWidget);
    await tester.pump(const Duration(seconds: 8));
    await tester.pump();
    expect(find.byKey(_result), findsNothing);
  });

  testWidgets('a touch only shows the session page', (tester) async {
    await enter(tester);
    await press(tester, LiveRoomCommand.show);
    expect(media.microphoneCommands, isEmpty);
    expect(find.byKey(_result), findsNothing);
  });

  testWidgets('while it opens, the room says so', (tester) async {
    await enter(tester);
    media.microphoneGate = Completer<void>();
    service.press(LiveRoomCommand.open, sessionId: roomSessionId);
    await tester.pump();
    await tester.pump();
    expect(find.text('جارٍ فتح الميكروفون…'), findsOneWidget);
    media.microphoneGate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('جارٍ فتح الميكروفون…'), findsNothing);
  });

  for (final (direction, reason) in [
    (
      TextDirection.rtl,
      'لم يُفتح ميكروفونك أثناء الرسالة الصوتية. يمكنك فتحه بعدها.'
    ),
    (
      TextDirection.ltr,
      'Your microphone did not turn on during the voice message. You can '
          'turn it on after.'
    ),
  ]) {
    testWidgets('a refused press says why, then works (${direction.name})',
        (tester) async {
      await enter(tester, direction: direction);
      final token = await voice.acquire();
      await press(tester, LiveRoomCommand.open);
      expect(find.text(reason), findsOneWidget);
      expect(media.microphoneCommands, isEmpty);

      token!.release();
      await tester.pumpAndSettle();
      expect(find.text(reason), findsNothing);
      expect(media.microphoneCommands, isEmpty);
      await press(tester, LiveRoomCommand.open);
      expect(media.microphoneCommands, [true]);
    });
  }

  testWidgets('without a connection the reason shows in the room',
      (tester) async {
    await enter(tester);
    await realtime.drop(offline: true);
    await outlastRealtimeRetries(tester);
    await press(tester, LiveRoomCommand.open);
    expect(
        find.text('لم يُفتح ميكروفونك لأن الاتصال انقطع. افتحه بعد عودة '
            'الاتصال.'),
        findsOneWidget);
    expect(media.microphoneCommands, isEmpty);
  });

  testWidgets('a dialog keeps its text, and the result shows above it',
      (tester) async {
    await enter(tester);
    await openDialog(tester);
    await press(tester, LiveRoomCommand.open);

    expect(find.text('half a note'), findsOneWidget);
    expect(media.microphoneCommands, [true]);
    expect(
        find
            .descendant(
                of: find.byKey(_result),
                matching: find.text('ميكروفونك مفتوح، والجميع يسمعك'))
            .hitTestable(),
        findsOneWidget);
  });

  testWidgets('a refused permission is said above a dialog too',
      (tester) async {
    permission.access = MicrophoneAccess.denied;
    await enter(tester, textScale: 2);
    await openDialog(tester);
    await press(tester, LiveRoomCommand.open);
    expect(
        find.descendant(
            of: find.byKey(_result),
            matching: find.text(
                'لم يُسمح باستخدام الميكروفون. ما زال بإمكانك الاستماع.')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a page over the room closes, then the press acts',
      (tester) async {
    await enter(tester);
    await openPage(tester);
    await press(tester, LiveRoomCommand.open);
    expect(find.text('Another page'), findsNothing);
    expect(media.microphoneCommands, [true]);
  });

  testWidgets('a page that stays drops the press', (tester) async {
    await enter(tester);
    await openPage(tester, mayClose: false);
    await press(tester, LiveRoomCommand.open);
    expect(find.text('Another page'), findsOneWidget);
    expect(media.microphoneCommands, isEmpty);
  });

  testWidgets(
      "this session's push shows the room, with no question and no change of "
      'the microphone', (tester) async {
    await enter(tester);
    final leave = ProviderScope.containerOf(
            tester.element(find.byType(SessionRoomScreen)))
        .read(leaveLiveRoomProvider);
    await openPage(tester);
    final result = leave(aboutSessionId: roomSessionId);
    await tester.pumpAndSettle();

    expect(await result, isFalse);
    expect(find.text('Another page'), findsNothing);
    expect(find.byKey(const Key('leaveQuestion')), findsNothing);
    expect(find.byType(SessionRoomScreen), findsOneWidget);
    expect(media.microphoneCommands, isEmpty);
  });

  testWidgets('leaving removes a result that is still shown', (tester) async {
    await enter(tester);
    await press(tester, LiveRoomCommand.close);
    expect(find.byKey(_result), findsOneWidget);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.byKey(_result), findsNothing);
  });
}
