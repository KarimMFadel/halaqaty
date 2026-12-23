import 'package:flutter/foundation.dart' show ValueListenable;
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/application/media_session.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/data/realtime_session_client.dart';
import 'package:halaqaty_mobile/features/sessions/data/session_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room/room_views.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_screen.dart';
import '../../helpers/fake_room_chat.dart';

void main() {
  testWidgets('dark participants show an initial and preserve raised hand',
      (tester) async {
    await tester.pumpWidget(_app(ModerationSessionApi(),
        realtime: RecordingRealtimeClient(),
        canStart: true,
        isModerator: false,
        direction: TextDirection.ltr,
        dark: true));
    await tester.tap(find.text('Start session'));
    await tester.pumpAndSettle();
    await _showPeople(tester);
    expect(find.text('أ'), findsOneWidget);
    expect(find.byIcon(Icons.pan_tool), findsOneWidget);
  });

  testWidgets('dark compact participant initials preserve graphemes',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final direction in TextDirection.values) {
      await tester.pumpWidget(const SizedBox.shrink());
      final api = ModerationSessionApi()
        ..participantsOverride = const [
          SessionParticipant(
              userId: 'one',
              displayName: '👩‍👩‍👧‍👦 Family',
              role: CircleRole.student,
              isCurrentlyPresent: true),
          SessionParticipant(
              userId: 'two',
              displayName: '',
              role: CircleRole.student,
              isCurrentlyPresent: true),
        ];
      await tester.pumpWidget(_app(api,
          realtime: RecordingRealtimeClient(),
          canStart: true,
          isModerator: false,
          direction: direction,
          dark: true,
          textScale: 2));
      await tester.tap(find.text(
          direction == TextDirection.rtl ? 'بدء الجلسة' : 'Start session'));
      await tester.pumpAndSettle();
      await _showPeople(tester);
      expect(find.text('👩‍👩‍👧‍👦'), findsOneWidget);
      expect(find.text('?'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  for (final direction in TextDirection.values) {
    final rtl = direction == TextDirection.rtl;
    testWidgets(
        'a teacher finds hand, mute everyone and lock under More, and '
        'per-person actions in people (${direction.name})', (tester) async {
      final semantics = tester.ensureSemantics();
      final realtime = RecordingRealtimeClient();
      await tester.pumpWidget(_app(ModerationSessionApi(),
          realtime: realtime,
          canStart: true,
          isModerator: true,
          direction: direction));
      await tester.tap(find.text(rtl ? 'بدء الجلسة' : 'Start session'));
      await tester.pumpAndSettle();

      expect(find.text(rtl ? 'إنهاء الجلسة' : 'End session'), findsOneWidget);
      // The bar shows how many hands are up (story 4, item 5).
      expect(
          find.bySemanticsLabel(
              RegExp(rtl ? 'يد مرفوعة واحدة' : '1 hand raised')),
          findsOneWidget);

      await tester.tap(find.byKey(const Key('sessionRoomMore')));
      await tester.pumpAndSettle();
      expect(find.text(rtl ? 'رفع يدي' : 'Raise my hand'), findsOneWidget);
      expect(find.text(rtl ? 'كتم الجميع' : 'Mute everyone'), findsOneWidget);
      expect(
          find.text(rtl ? 'قفل الجلسة' : 'Lock the session'), findsOneWidget);
      await tester.tap(find.text(rtl ? 'رفع يدي' : 'Raise my hand'));
      await tester.pumpAndSettle();
      expect(realtime.raiseCalls, 1);

      await _showPeople(tester);
      expect(find.text(rtl ? 'كتم' : 'Mute'), findsWidgets);
      expect(find.text(rtl ? 'عمر عبدالله' : 'عمر عبدالله'), findsOneWidget);
      expect(find.text(rtl ? 'طالب · رافع اليد' : 'Student · Hand raised'),
          findsOneWidget);
      semantics.dispose();
    });
  }

  testWidgets('a student has a hand button and no teacher actions',
      (tester) async {
    final realtime = RecordingRealtimeClient();
    await tester.pumpWidget(_app(ModerationSessionApi(),
        realtime: realtime,
        canStart: false,
        isModerator: false,
        direction: TextDirection.rtl));
    await tester.tap(find.text('انضمام'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('sessionRoomMore')), findsNothing);
    expect(find.text('إنهاء الجلسة'), findsNothing);
    await _showPeople(tester);
    expect(find.text('كتم'), findsNothing);
    expect(find.byKey(const Key('participantMenu-student-1')), findsNothing);

    await tester.tap(find.byKey(const Key('sessionRoomHand')));
    await tester.pump();
    expect(realtime.raiseCalls, 1);
  });

  testWidgets('T104: a student can report or block a person in the room',
      (tester) async {
    await tester.pumpWidget(_app(ModerationSessionApi(),
        realtime: RecordingRealtimeClient(),
        canStart: false,
        isModerator: false,
        direction: TextDirection.rtl));
    await tester.tap(find.text('انضمام'));
    await tester.pumpAndSettle();
    await _showPeople(tester);

    final menu = find.byKey(const Key('personSafetyMenu-student-1'));
    expect(menu, findsOneWidget);
    expect(tester.getSize(menu).shortestSide, greaterThanOrEqualTo(48));
    await tester.tap(menu);
    await tester.pumpAndSettle();
    expect(find.text('الإبلاغ عن هذا الشخص'), findsOneWidget);
    expect(find.textContaining('حظر '), findsOneWidget);
  });

  testWidgets('T104: a teacher reports or blocks from the participant menu',
      (tester) async {
    await tester.pumpWidget(_app(ModerationSessionApi(),
        realtime: RecordingRealtimeClient(),
        canStart: true,
        isModerator: true,
        direction: TextDirection.ltr));
    await tester.tap(find.text('Start session'));
    await tester.pumpAndSettle();
    await _showPeople(tester);

    expect(find.byKey(const Key('personSafetyMenu-student-1')), findsNothing);
    await tester.tap(find.byKey(const Key('participantMenu-student-1')));
    await tester.pumpAndSettle();
    expect(find.text('Report this person'), findsOneWidget);
    expect(find.textContaining('Block '), findsOneWidget);
  });

  testWidgets('T104: a teacher is offered unblock for a person they blocked',
      (tester) async {
    await tester.pumpWidget(_app(ModerationSessionApi(),
        realtime: RecordingRealtimeClient(),
        canStart: true,
        isModerator: true,
        direction: TextDirection.ltr,
        blockedIds: const ['student-1']));
    await tester.tap(find.text('Start session'));
    await tester.pumpAndSettle();
    await _showPeople(tester);

    // The first open loads the block list; the second shows what it holds.
    await tester.tap(find.byKey(const Key('participantMenu-student-1')));
    await tester.pumpAndSettle();
    await tester.tapAt(Offset.zero);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('participantMenu-student-1')));
    await tester.pumpAndSettle();

    expect(find.text('Unblock'), findsOneWidget);
    expect(find.textContaining('Block '), findsNothing);
  });

  testWidgets('non-moderator never sees the end-session control',
      (tester) async {
    await tester.pumpWidget(_app(ModerationSessionApi(),
        realtime: RecordingRealtimeClient(),
        canStart: false,
        isModerator: false,
        direction: TextDirection.ltr));
    await tester.tap(find.text('Join'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('sessionRoomEndSession')), findsNothing);
  });

  testWidgets('destructive actions are separated and use error theme roles',
      (tester) async {
    await tester.pumpWidget(_app(ModerationSessionApi(),
        realtime: RecordingRealtimeClient(),
        canStart: true,
        isModerator: true,
        direction: TextDirection.rtl));
    await tester.tap(find.text('بدء الجلسة'));
    await tester.pumpAndSettle();

    final scheme = Theme.of(tester.element(find.byType(Scaffold))).colorScheme;
    final end = find.byKey(const Key('sessionRoomEndSession'));
    expect(end, findsOneWidget);
    final endButton = tester.widget<FilledButton>(end);
    expect(endButton.style?.backgroundColor?.resolve(const <WidgetState>{}),
        scheme.errorContainer);

    await _showPeople(tester);
    // Per-participant moderation actions meet the 48dp target floor (FR-013).
    final mute = find.widgetWithText(TextButton, 'كتم').first;
    expect(tester.getSize(mute).height, greaterThanOrEqualTo(48));
    expect(tester.getSize(mute).width, greaterThanOrEqualTo(48));

    final menu = find.byKey(const Key('participantMenu-student-1'));
    expect(tester.getSize(menu).shortestSide, greaterThanOrEqualTo(48));
    await tester.tap(menu);
    await tester.pumpAndSettle();
    final remove = find.text('إزالة من الجلسة');
    expect(tester.widget<Text>(remove).style?.color, scheme.error);
    expect(
        tester
            .getSize(find.ancestor(
                of: remove,
                matching: find
                    .byWidgetPredicate((widget) => widget is PopupMenuItem)))
            .height,
        greaterThanOrEqualTo(48));
  });

  testWidgets('removing someone asks once, and Cancel removes nobody',
      (tester) async {
    final api = ModerationSessionApi();
    await tester.pumpWidget(_app(api,
        realtime: RecordingRealtimeClient(),
        canStart: true,
        isModerator: true,
        direction: TextDirection.ltr));
    await tester.tap(find.text('Start session'));
    await tester.pumpAndSettle();
    await _showPeople(tester);

    Future<void> askToRemove() async {
      await tester.tap(find.byKey(const Key('participantMenu-student-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove from the session'));
      await tester.pumpAndSettle();
    }

    await askToRemove();
    expect(find.text('Remove عمر عبدالله from the session?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(api.removed, isEmpty);

    await askToRemove();
    await tester.tap(find.byKey(const Key('confirmRemoveParticipant')));
    await tester.pumpAndSettle();
    expect(api.removed, ['student-1']);
  });

  testWidgets('Back closes the menu, then people, and only then asks to leave',
      (tester) async {
    await tester.pumpWidget(_app(ModerationSessionApi(),
        realtime: RecordingRealtimeClient(),
        canStart: true,
        isModerator: true,
        direction: TextDirection.ltr));
    await tester.tap(find.text('Start session'));
    await tester.pumpAndSettle();
    await _showPeople(tester);
    await tester.tap(find.byKey(const Key('participantMenu-student-1')));
    await tester.pumpAndSettle();

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Remove from the session'), findsNothing);
    expect(find.byType(RoomPeopleView), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(RoomPeopleView), findsNothing);
    final question = find.byWidgetPredicate((widget) =>
        widget.key == const Key('leaveQuestion') ||
        widget.key == const Key('lastManagerDialog'));
    expect(question, findsNothing);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(question, findsOneWidget, reason: 'the leave question comes last');
  });

  testWidgets('a manager can mute the other managers', (tester) async {
    final api = ModerationSessionApi()
      ..participantsOverride = const [
        SessionParticipant(
            userId: 'teacher-1',
            displayName: 'Ahmad',
            role: CircleRole.teacher,
            isCurrentlyPresent: true),
        SessionParticipant(
            userId: 'supervisor-1',
            displayName: 'Salem',
            role: CircleRole.supervisor,
            isCurrentlyPresent: true),
      ];
    await tester.pumpWidget(_app(api,
        realtime: RecordingRealtimeClient(),
        canStart: true,
        isModerator: true,
        direction: TextDirection.ltr));
    await tester.tap(find.text('Start session'));
    await tester.pumpAndSettle();
    await _showPeople(tester);

    for (final name in ['Ahmad', 'Salem']) {
      final mute = find.bySemanticsLabel('Mute $name');
      await tester.ensureVisible(mute);
      await tester.tap(mute);
      await tester.pumpAndSettle();
    }
    expect(api.muted, ['teacher-1', 'supervisor-1']);
  });

  testWidgets('an empty participant list explains the empty state',
      (tester) async {
    await tester.pumpWidget(_app(
        ModerationSessionApi()..participantsOverride = const [],
        realtime: RecordingRealtimeClient(),
        canStart: false,
        isModerator: false,
        direction: TextDirection.ltr));
    await tester.tap(find.text('Join'));
    await tester.pumpAndSettle();
    await _showPeople(tester);

    expect(find.text('No participants are present yet'), findsOneWidget);
  });
}

/// People open in place of the turn (F-020 story 4).
Future<void> _showPeople(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('sessionRoomPeople')));
  await tester.pumpAndSettle();
}

Widget _app(SessionApiClient api,
        {required RecordingRealtimeClient realtime,
        required bool canStart,
        required bool isModerator,
        required TextDirection direction,
        bool dark = false,
        double textScale = 1,
        List<String> blockedIds = const []}) =>
    ProviderScope(
      overrides: [
        ...fakeRoomChatOverrides(blockedIds: blockedIds),
        sessionRoomControllerProvider('session-1').overrideWith(
          (ref) => SessionRoomController(
              api,
              () async => (token: 'token', sessionId: 'session'),
              NoopMediaSession(),
              realtime: realtime,
              isModerator: isModerator),
        ),
      ],
      child: MaterialApp(
        theme: dark ? ThemeData.dark() : ThemeData.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Directionality(
          textDirection: direction,
          child: SessionRoomScreen(sessionId: 'session-1', canStart: canStart),
        ),
      ),
    );

class NoopMediaSession implements MediaSession {
  @override
  ValueListenable<int> get participantChanges => ValueNotifier(0);

  @override
  bool get wasRemoved => false;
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

class RecordingRealtimeClient implements RealtimeSessionClient {
  int raiseCalls = 0;
  int lowerCalls = 0;
  final StreamController<RealtimeSessionEvent> _events =
      StreamController<RealtimeSessionEvent>.broadcast();

  @override
  Stream<RealtimeSessionEvent> sessionEvents(String liveSessionId,
          {required String token, required String backendSessionId}) =>
      _events.stream;

  @override
  Future<void> raiseHand(String liveSessionId) async {
    raiseCalls++;
  }

  @override
  Future<void> lowerHand(String liveSessionId) async {
    lowerCalls++;
  }

  @override
  Future<void> dispose() => _events.close();
}

class ModerationSessionApi extends SessionApiClient {
  ModerationSessionApi() : super(Dio());

  List<SessionParticipant>? participantsOverride;
  final muted = <String>[];
  final removed = <String>[];

  @override
  Future<void> removeParticipant(
          {required String token,
          required String sessionId,
          required String liveSessionId,
          required String userId}) async =>
      removed.add(userId);

  @override
  Future<void> muteParticipant(
          {required String token,
          required String sessionId,
          required String liveSessionId,
          required String userId}) async =>
      muted.add(userId);

  @override
  Future<SessionConnection> start(
          {required String token,
          required String sessionId,
          required String liveSessionId}) async =>
      _connection();

  @override
  Future<SessionConnection> join(
          {required String token,
          required String sessionId,
          required String liveSessionId}) async =>
      _connection();

  @override
  Future<List<SessionParticipant>> participants(
          {required String token,
          required String sessionId,
          required String liveSessionId}) async =>
      participantsOverride ?? _participants;
}

final _participants = [
  const SessionParticipant(
      userId: 'teacher-1',
      displayName: 'أحمد الشيخ',
      role: CircleRole.teacher,
      isCurrentlyPresent: true),
  SessionParticipant(
      userId: 'student-1',
      displayName: 'عمر عبدالله',
      role: CircleRole.student,
      isCurrentlyPresent: true,
      handRaisedAt: DateTime.utc(2026, 1, 1)),
];

SessionConnection _connection() => SessionConnection(
      session: const SessionModel(
          id: 'session-1',
          circleId: 'circle-1',
          status: 'active',
          mediaMode: 'audio',
          participantCount: 2,
          isLocked: false),
      mediaConnection: MediaConnection(
          endpoint: 'wss://media.example',
          credential: 'credential',
          expiresAt: DateTime.now().add(const Duration(minutes: 1))),
    );
