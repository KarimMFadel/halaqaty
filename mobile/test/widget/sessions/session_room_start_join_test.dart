import 'package:flutter/foundation.dart' show ValueListenable;
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/design/logo_pen.dart';
import 'package:halaqaty_mobile/features/sessions/application/media_session.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/data/realtime_session_client.dart';
import 'package:halaqaty_mobile/features/sessions/data/session_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_screen.dart';
import '../../helpers/fake_room_chat.dart';

void main() {
  testWidgets('renders Arabic RTL loading and student join action',
      (tester) async {
    final api = WidgetSessionApi();
    await tester
        .pumpWidget(_app(api, canStart: false, direction: TextDirection.rtl));
    await tester.tap(find.text('انضمام'));
    await tester.pump();

    expect(find.byType(LogoPen), findsOneWidget);
    expect(find.text('جارٍ دخول الحلقة...'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('تم الاتصال. يمكنك الاستماع الآن.'),
        findsOneWidget);
  });

  testWidgets('renders Arabic start/join error', (tester) async {
    await tester.pumpWidget(_app(FailingWidgetSessionApi(),
        canStart: true, direction: TextDirection.rtl));
    await tester.tap(find.text('بدء الجلسة'));
    await tester.pumpAndSettle();

    expect(find.text('تعذر الاتصال'), findsOneWidget);
    expect(find.textContaining('start failed'), findsNothing);
  });

  testWidgets(
      'primary join action is dominant and the audio-only status is clear on entry',
      (tester) async {
    await tester.pumpWidget(_app(WidgetSessionApi(),
        canStart: false, direction: TextDirection.rtl));

    expect(find.text('جلسة صوتية فقط'), findsOneWidget);
    final primary = find.byKey(const Key('sessionRoomPrimaryAction'));
    expect(primary, findsOneWidget);
    expect(find.descendant(of: primary, matching: find.text('انضمام')),
        findsOneWidget);
    final size = tester.getSize(primary);
    expect(size.height, greaterThanOrEqualTo(48));
    // The dominant action spans the content width instead of trailing at the
    // bottom among secondary controls.
    expect(size.width, greaterThan(400));
  });

  testWidgets('connected state shows no enabled Join/Start primary action',
      (tester) async {
    await tester.pumpWidget(_app(WidgetSessionApi(),
        canStart: false, direction: TextDirection.rtl));
    await tester.tap(find.text('انضمام'));
    await tester.pumpAndSettle();

    expect(find.bySemanticsLabel('تم الاتصال. يمكنك الاستماع الآن.'),
        findsOneWidget);
    expect(find.byKey(const Key('sessionRoomPrimaryAction')), findsNothing);
    expect(find.text('انضمام'), findsNothing);
  });

  testWidgets('completed history opens attendance without a join action',
      (tester) async {
    await tester.pumpWidget(_app(
      WidgetSessionApi(),
      canStart: false,
      direction: TextDirection.ltr,
      isEnded: true,
    ));

    expect(find.text('Session ended'), findsOneWidget);
    expect(find.byKey(const Key('sessionReviewAttendance')), findsOneWidget);
    expect(find.byKey(const Key('sessionRoomPrimaryAction')), findsNothing,
        reason: 'an ended session offers no way in');
  });

  testWidgets('a long wait to enter says so, then offers to leave, then stops',
      (tester) async {
    await tester.pumpWidget(_app(_SilentSessionApi(),
        canStart: false, direction: TextDirection.ltr));
    await tester.tap(find.text('Join'));
    await tester.pump();
    expect(find.text('Entering the circle...'), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    expect(
        find.text('Entering is taking longer than usual...'), findsOneWidget);
    expect(find.byKey(const Key('sessionRoomLeave')), findsNothing);

    await tester.pump(const Duration(seconds: 10));
    expect(find.text('Still trying. You can wait or go back.'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Go back'), findsOneWidget);

    await tester.pump(const Duration(seconds: 15));
    expect(find.text('Something went wrong'), findsOneWidget);
    expect(find.textContaining('internet'), findsNothing);
    expect(find.byKey(const Key('sessionRoomRetry')), findsOneWidget);
  });

  testWidgets('connection status changes are announced in a live region',
      (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(_app(WidgetSessionApi(),
        canStart: false, direction: TextDirection.ltr));
    await tester.tap(find.text('Join'));
    await tester.pumpAndSettle();

    final status = tester
        .getSemantics(find.bySemanticsLabel('Connected. You can listen now.'));
    expect(status.flagsCollection.isLiveRegion, isTrue);
    semantics.dispose();
  });

  testWidgets('keeps the primary action and status reachable at 2.0 text scale',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app(WidgetSessionApi(),
        canStart: false,
        direction: TextDirection.rtl,
        textScaler: const TextScaler.linear(2)));

    // The dominant action is reachable before connecting...
    expect(find.byKey(const Key('sessionRoomPrimaryAction')), findsOneWidget);
    await tester.tap(find.text('انضمام'));
    await tester.pumpAndSettle();

    // ...and once connected the status alone carries the state (no
    // contradictory re-join action), still without overflow.
    expect(find.bySemanticsLabel('تم الاتصال. يمكنك الاستماع الآن.'),
        findsOneWidget);
    expect(find.byKey(const Key('sessionRoomPrimaryAction')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'retryable error header stays usable at 2.0 text scale on a small screen',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app(FailingWidgetSessionApi(),
        canStart: true,
        direction: TextDirection.rtl,
        textScaler: const TextScaler.linear(2)));
    await tester.tap(find.text('بدء الجلسة'));
    await tester.pumpAndSettle();

    expect(find.text('تعذر الاتصال'), findsOneWidget);
    expect(find.byKey(const Key('sessionRoomRetry')), findsOneWidget);
    expect(find.byKey(const Key('sessionRoomLeave')), findsOneWidget);
    expect(find.byKey(const Key('sessionRoomPrimaryAction')), findsNothing,
        reason: 'Retry is the way back in');
    for (final key in ['sessionRoomRetry', 'sessionRoomLeave']) {
      expect(find.byKey(Key(key)).hitTestable(), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });
}

Widget _app(SessionApiClient api,
        {required bool canStart,
        required TextDirection direction,
        TextScaler textScaler = TextScaler.noScaling,
        bool isEnded = false}) =>
    ProviderScope(
      overrides: [
        ...fakeRoomChatOverrides(),
        sessionRoomControllerProvider('session-1').overrideWith(
          (ref) => SessionRoomController(
              api,
              () async => (token: 'token', sessionId: 'session'),
              NoopMediaSession(),
              realtime: EmptyRealtimeClient()),
        ),
      ],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: textScaler),
          child: child!,
        ),
        home: Directionality(
          textDirection: direction,
          child: SessionRoomScreen(
            sessionId: 'session-1',
            canStart: canStart,
            isEnded: isEnded,
          ),
        ),
      ),
    );

class NoopMediaSession implements MediaSession {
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
  Future<void> setMicrophoneEnabled(bool enabled) async {}
}

class EmptyRealtimeClient implements RealtimeSessionClient {
  final StreamController<RealtimeSessionEvent> _events =
      StreamController<RealtimeSessionEvent>.broadcast();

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

class WidgetSessionApi extends SessionApiClient {
  WidgetSessionApi() : super(Dio());
  @override
  Future<SessionConnection> join(
          {required String token,
          required String sessionId,
          required String liveSessionId}) =>
      Future<SessionConnection>.delayed(
          const Duration(milliseconds: 50), _connection);

  @override
  Future<List<SessionParticipant>> participants(
          {required String token,
          required String sessionId,
          required String liveSessionId}) async =>
      const [];
}

class FailingWidgetSessionApi extends SessionApiClient {
  FailingWidgetSessionApi() : super(Dio());
  @override
  Future<SessionConnection> start(
          {required String token,
          required String sessionId,
          required String liveSessionId}) =>
      Future.error(StateError('start failed'));
}

SessionConnection _connection() => SessionConnection(
      session: const SessionModel(
          id: 'session-1',
          circleId: 'circle-1',
          status: 'active',
          mediaMode: 'audio',
          participantCount: 1,
          isLocked: false),
      mediaConnection: MediaConnection(
          endpoint: 'wss://media.example',
          credential: 'credential',
          expiresAt: DateTime.now().add(const Duration(minutes: 1))),
    );

/// A server that never answers.
class _SilentSessionApi extends SessionApiClient {
  _SilentSessionApi() : super(Dio());

  @override
  Future<SessionConnection> join(
          {required String token,
          required String sessionId,
          required String liveSessionId}) =>
      Completer<SessionConnection>().future;
}
