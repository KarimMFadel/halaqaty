import 'package:flutter/foundation.dart' show ValueListenable;
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/sessions/application/media_session.dart';
import 'package:halaqaty_mobile/features/sessions/application/microphone_permission.dart';
import 'package:halaqaty_mobile/features/sessions/application/queue_controller.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/data/queue_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/data/realtime_session_client.dart';
import 'package:halaqaty_mobile/features/sessions/data/session_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/queue/queue_grading_panel.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_screen.dart';
import 'package:integration_test/integration_test.dart';

import '../test/helpers/floating_menu.dart';
import '../test/widget/progress/progress_test_app.dart';
import '../test/helpers/halaqaty_test_app.dart';
import '../test/helpers/fake_room_chat.dart';
import '../test/helpers/stub_auth_notifier.dart';

const _liveSessionId = 'live-session-1';

/// Bounded wait for dialog/dropdown open-close transitions to finish.

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Queue flow: manager mutations keep the separate student microphone untouched',
    (tester) async {
      final backend = _QueueFlowBackend();
      final managerMedia = _RecordingMediaSession();
      final realtime = _StreamingRealtimeClient();
      final sessionApi = _QueueFlowSessionApi();
      final queue = QueueController(
        backend,
        () async => (token: 'token', sessionId: 'backend-session'),
        realtime: realtime,
        isManager: true,
      );
      final room = SessionRoomController(
        sessionApi,
        () async => (token: 'token', sessionId: 'backend-session'),
        managerMedia,
        realtime: realtime,
        isModerator: true,
        queue: queue,
      );
      addTearDown(queue.dispose);
      final student = _StudentRoomFixture();
      addTearDown(student.dispose);
      await student.room.join(_liveSessionId);
      expect(student.room.state.status, SessionRoomStatus.connected);
      expect(
          student.media.connectedRoom?.endpoint, 'wss://student-media.example');
      // Everyone enters with the microphone off; the student opens their own.
      expect(student.media.microphoneEnabled.value, isFalse);
      await student.room.openMicrophone();
      expect(student.media.microphoneEnabled.value, isTrue);
      student.media.microphoneCommands = 0;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...fakeRoomChatOverrides(),
            // The round form looks up earlier sessions; here there are none.
            authControllerProvider.overrideWith((_) => StubAuthNotifier()),
            sessionRoomControllerProvider(_liveSessionId).overrideWith(
              (_) => room,
            ),
          ],
          child: HalaqatyTestApp(
            initialRoute: '/session',
            routes: {
              '/session': (_) => const SessionRoomScreen(
                    sessionId: _liveSessionId,
                  ),
            },
          ),
        ),
      );

      // The manager connects independently from the student media room.
      await tester.tap(find.text('Join'));
      await _pumpUntil(
          tester, () => room.state.status == SessionRoomStatus.connected);
      expect(room.state.status, SessionRoomStatus.connected);

      // Prepare goes through the round-details dialog, not the controller.
      await _tapVisible(
          tester, find.widgetWithText(FilledButton, 'Prepare a round'));
      await tester.pumpAndSettle();
      await chooseInMenu(tester, 'Surah', '2. Al-Baqarah');
      await chooseInMenu(tester, 'To Ayah', '5');
      await tester.tap(find.bySemanticsLabel('Confirm'));
      await _pumpUntil(tester, () => queue.state.queue?.roundNumber == 1);
      expect(queue.state.queue?.lifecycle, 'active');

      await tester.ensureVisible(find.byKey(const Key('queueNextStep')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('queueNextStep')));
      await tester.pump();
      expect(queue.state.queue?.selectedEntryId, 'entry-1');

      await tester.tap(find.bySemanticsLabel('Start recitation'));
      await tester.pump();
      expect(_entry(queue, 'entry-1').status, 'reciting');
      // Manager queue actions never touch the separate student microphone.
      expect(student.media.microphoneCommands, isZero);

      // Move entry-2 to position 1 through the move dialog while entry-1
      // keeps reciting.
      await _manageRound(tester, 'Move a student in round 1');
      expect(find.text('Student B'), findsWidgets);
      await tester.enterText(_editableWithin('New position'), '1');
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('Confirm'));
      await _pumpUntil(tester, () => _entry(queue, 'entry-2').position == 1);
      expect(_entry(queue, 'entry-1').status, 'reciting');

      // Skipping a student who started is asked once, by name.
      await _tapVisible(tester, find.byKey(const Key('queueBesideStep')));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(
          of: find.byType(AlertDialog), matching: find.text('Skip')));
      await tester.pumpAndSettle();
      expect(_entry(queue, 'entry-1').status, 'skipped');

      // The next round is prepared from Manage round.
      await _manageRound(tester, 'Prepare round 2');
      await tester.tap(find.bySemanticsLabel('Confirm'));
      await _pumpUntil(tester, () => queue.state.queue?.roundNumber == 2);
      expect(queue.state.queue?.lifecycle, 'active');

      // A realtime transport closure reconnects by itself after a second
      // (OQ-052, F-020 T043), then replaces the queue and who is present
      // from GET, without touching the audio.
      final queueFetchesBeforeReconnect = backend.queueFetches;
      final participantsBeforeDisconnect = sessionApi.participantsCalls;
      backend.replaceAuthoritativeSnapshot(roundNumber: 9);
      await realtime.disconnect();
      await _pumpUntil(
          tester, () => room.state.status == SessionRoomStatus.loading);
      await _pumpUntil(
          tester,
          () =>
              realtime.sessionEventsCalls == 2 &&
              room.state.status == SessionRoomStatus.connected);
      expect(sessionApi.participantsCalls, participantsBeforeDisconnect + 1);
      expect(backend.queueFetches, queueFetchesBeforeReconnect + 1);
      expect(queue.state.queue?.roundNumber, 9);

      expect(student.media.microphoneEnabled.value, isTrue);
      expect(student.media.microphoneCommands, isZero);
    },
  );

  testWidgets('T062: complete, correct, prepare, and end keeps session usable',
      (tester) async {
    final backend = _QueueFlowBackend();
    final realtime = _StreamingRealtimeClient();
    final queueController = QueueController(
      backend,
      () async => (token: 'token', sessionId: 'backend-session'),
      realtime: realtime,
      isManager: true,
    );
    final room = SessionRoomController(
      _QueueFlowSessionApi(),
      () async => (token: 'token', sessionId: 'backend-session'),
      _RecordingMediaSession(),
      realtime: realtime,
      isModerator: true,
      queue: queueController,
    );
    addTearDown(room.dispose);

    await room.join(_liveSessionId);
    await queueController.prepareRound(
      roundType: 'revision',
      range: (surahId: 2, fromAyah: 1, toSurahId: 2, toAyah: 5),
      gradingRequired: false,
    );
    await queueController.advance();
    await queueController.startEntry('entry-1');
    await queueController.completeEntry(entryId: 'entry-1');
    expect(
      queueController.state.queue!.entries
          .firstWhere((entry) => entry.id == 'entry-1')
          .status,
      'completed',
    );

    await queueController.correctGrade(
        entryId: 'entry-1', grade: 'good', notes: 'Review tajweed');
    expect(backend.correctedGrade, 'good');
    expect(backend.correctedNotes, 'Review tajweed');

    await queueController.prepareRound(
      roundType: 'revision',
      range: (surahId: 2, fromAyah: 1, toSurahId: 2, toAyah: 5),
      gradingRequired: false,
    );
    expect(queueController.state.queue!.roundNumber, 2);
    await room.endSession();
    expect(room.state.status, SessionRoomStatus.ended);
  });

  testWidgets('a round across Surahs, completed where the student stopped',
      (tester) async {
    final backend = _QueueFlowBackend();
    final realtime = _StreamingRealtimeClient();
    final queue = QueueController(
      backend,
      () async => (token: 'token', sessionId: 'backend-session'),
      realtime: realtime,
      isManager: true,
    );
    final room = SessionRoomController(
      _QueueFlowSessionApi(),
      () async => (token: 'token', sessionId: 'backend-session'),
      _RecordingMediaSession(),
      realtime: realtime,
      isModerator: true,
      queue: queue,
    );
    addTearDown(queue.dispose);
    await room.join(_liveSessionId);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        ...fakeRoomChatOverrides(),
        // The step after the turn formats for the signed-in teacher.
        authControllerProvider.overrideWith((_) => ProgressTestAuth()),
        sessionRoomControllerProvider(_liveSessionId).overrideWith((_) => room),
      ],
      child: const HalaqatyTestApp(
          home: SessionRoomScreen(sessionId: _liveSessionId)),
    ));
    await tester.pumpAndSettle();
    final grading = find.byType(QueueGradingPanel);
    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap(find.widgetWithText(FilledButton, 'Prepare a round'));
    await chooseInMenu(tester, 'Surah', '78. An-Naba');
    await tap(find.byKey(const Key('rangeEndsElsewhere')));
    await chooseInOpenMenu(tester, '114. An-Nas');
    await tap(find.byType(SwitchListTile));
    await tap(find.bySemanticsLabel('Confirm'));
    expect(find.text('Round 1 · Near revision'), findsOneWidget);
    expect(visibleText('An-Naba 1 – An-Nas 6'), findsOneWidget);

    await queue.advance();
    await queue.startEntry('entry-1');
    await tester.pumpAndSettle();
    // Grading opens in place after the recitation.
    await tap(find.text('Finish recitation'));
    await tap(find.descendant(
        of: grading, matching: find.byKey(const Key('recitedRangeEdit'))));
    await tap(menuField('To Surah'));
    await chooseInOpenMenu(tester, '79. An-Naziat');
    await chooseInOpenMenu(tester, '20');
    await tap(find.descendant(of: grading, matching: find.text('Good')));
    await tap(find.descendant(of: grading, matching: find.text('Save grade')));

    expect(backend.completedRanges,
        [(surahId: 78, fromAyah: 1, toSurahId: 79, toAyah: 20)]);
    // Nobody here can be given an assignment, so the round goes on at once.
    expect(find.byKey(const Key('queueNextStep')), findsOneWidget);
    expect(find.byKey(const Key('assignmentNotNow')), findsNothing);
  });

  testWidgets('prepared queue reorder and policy save update the room snapshot',
      (tester) async {
    final backend = _QueueFlowBackend(preparedMode: true);
    final realtime = _StreamingRealtimeClient();
    final queue = QueueController(
      backend,
      () async => (token: 'token', sessionId: 'backend-session'),
      realtime: realtime,
      isManager: true,
    );
    final room = SessionRoomController(
      _QueueFlowSessionApi(),
      () async => (token: 'token', sessionId: 'backend-session'),
      _RecordingMediaSession(),
      realtime: realtime,
      isModerator: true,
      queue: queue,
    );
    addTearDown(queue.dispose);
    await room.join(_liveSessionId);
    await queue.prepareRound(
      roundType: 'revision',
      range: (surahId: 2, fromAyah: 1, toSurahId: 2, toAyah: 5),
      gradingRequired: false,
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [
        ...fakeRoomChatOverrides(),
        sessionRoomControllerProvider(_liveSessionId).overrideWith((_) => room),
      ],
      child: const HalaqatyTestApp(
          home: SessionRoomScreen(sessionId: _liveSessionId)),
    ));
    await tester.pump();

    await _manageRound(tester, 'Change the order of round 1');
    await tester.tap(find.byKey(const Key('queueMoveDown-student-1')));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await _pumpUntil(tester, () => backend.preorder.first == 'student-2');
    expect(queue.state.queue!.preorder.first.studentId, 'student-2');

    await _manageRound(tester, 'Queue settings');
    await tester.tap(find.byKey(const Key('queuePolicyOptOut')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Auto approve').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await _pumpUntil(
        tester, () => queue.state.queue!.policy.optOut == 'auto_approve');
    expect(queue.state.actionErrorMessage, isNull);
  });
}

/// Opens Manage round and picks [item].
Future<void> _manageRound(WidgetTester tester, String item) async {
  await _tapVisible(tester, find.byKey(const Key('queueManageRound')));
  await tester.pumpAndSettle();
  await tester.tap(find.text(item));
  await tester.pumpAndSettle();
}

/// The fixed header, with its microphone button, can cover a queue action on a
/// short screen until the panel scrolls.
Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition() && DateTime.now().isBefore(deadline)) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  await tester.pump();
  expect(condition(), isTrue, reason: 'Timed out waiting for the session room');
}

/// Locates the editable text of a field labeled via its Semantics wrapper.
Finder _editableWithin(String label) => find.descendant(
      of: find.bySemanticsLabel(label),
      matching: find.byType(EditableText),
    );

QueueEntry _entry(QueueController controller, String entryId) =>
    controller.state.queue!.entries.singleWhere((entry) => entry.id == entryId);

class _QueueFlowBackend extends QueueApiClient {
  _QueueFlowBackend({this.preparedMode = false}) : super(Dio());

  final bool preparedMode;
  List<String> preorder = ['student-1', 'student-2'];
  String optOutPolicy = 'approval_required';
  int policyVersion = 1;

  int queueFetches = 0;
  int _roundNumber = 0;
  int _queueVersion = 0;
  String? _selectedEntryId;
  List<_BackendEntry> _entries = const [];
  final completedRanges = <RecitationRange?>[];
  RecitationRange _range = (surahId: 2, fromAyah: 1, toSurahId: 2, toAyah: 5);
  bool _grading = false;
  String? correctedGrade;
  String? correctedNotes;

  void replaceAuthoritativeSnapshot({required int roundNumber}) {
    _roundNumber = roundNumber;
    _queueVersion += 10;
  }

  @override
  Future<QueueState> getQueue({
    required String token,
    required String sessionId,
    required String liveSessionId,
  }) async {
    queueFetches++;
    // Like the server: no round yet is a 404.
    if (_roundNumber == 0) {
      throw const QueueApiException(
          statusCode: 404, code: 'ERR_NOT_FOUND', message: 'No round');
    }
    return _snapshot();
  }

  @override
  Future<QueueState> prepareRound({
    required String token,
    required String sessionId,
    required String liveSessionId,
    required String roundType,
    required RecitationRange range,
    required bool gradingRequired,
    List<String>? studentOrder,
    String? idempotencyKey,
  }) async {
    _range = range;
    _grading = gradingRequired;
    _roundNumber++;
    _queueVersion++;
    _selectedEntryId = null;
    _entries = const [
      _BackendEntry('entry-1', 'student-1', 'Student A', 1, 'waiting', 1),
      _BackendEntry('entry-2', 'student-2', 'Student B', 2, 'waiting', 1),
    ];
    return _snapshot();
  }

  @override
  Future<QueueState> reorder({
    required String token,
    required String sessionId,
    required String liveSessionId,
    required List<String> orderedIds,
    required int expectedVersion,
    String? roundId,
    String? idempotencyKey,
  }) async {
    if (expectedVersion != _queueVersion) throw StateError('Stale queue');
    preorder = List.of(orderedIds);
    _queueVersion++;
    return _snapshot();
  }

  @override
  Future<QueuePolicy> updatePolicy({
    required String token,
    required String sessionId,
    required String liveSessionId,
    required int expectedVersion,
    String? population,
    String? unfinishedFinalization,
    String? optOut,
    String? gradeVisibility,
    String? gradeCorrection,
    String? idempotencyKey,
  }) async {
    if (expectedVersion != policyVersion) throw StateError('Stale policy');
    optOutPolicy = optOut ?? optOutPolicy;
    policyVersion++;
    return _snapshot().policy;
  }

  @override
  Future<QueueState> advance({
    required String token,
    required String sessionId,
    required String liveSessionId,
    required int expectedVersion,
    String? idempotencyKey,
  }) async {
    _queueVersion++;
    _selectedEntryId =
        _entries.firstWhere((entry) => entry.status == 'waiting').id;
    return _snapshot();
  }

  @override
  Future<QueueState> moveEntry({
    required String token,
    required String sessionId,
    required String liveSessionId,
    required String entryId,
    required int newPosition,
    required int expectedVersion,
    String? idempotencyKey,
  }) async {
    _queueVersion++;
    final moved = _entries.singleWhere((entry) => entry.id == entryId);
    _entries = [
      moved.copyWith(position: newPosition, version: moved.version + 1),
      for (final entry in _entries)
        if (entry.id != entryId && entry.position >= newPosition)
          entry.copyWith(position: entry.position + 1)
        else if (entry.id != entryId)
          entry,
    ];
    return _snapshot();
  }

  @override
  Future<QueueState> updateEntryStatus({
    required String token,
    required String sessionId,
    required String liveSessionId,
    required String entryId,
    required String status,
    required int expectedEntryVersion,
    String? idempotencyKey,
  }) async {
    _queueVersion++;
    _entries = _entries
        .map((entry) => entry.id == entryId
            ? entry.copyWith(
                status: status,
                version: entry.version + 1,
              )
            : entry)
        .toList(growable: false);
    if (status == 'skipped') _selectedEntryId = null;
    return _snapshot();
  }

  @override
  Future<QueueState> completeEntry({
    required String token,
    required String sessionId,
    required String liveSessionId,
    required String entryId,
    required int expectedEntryVersion,
    String? grade,
    String? notes,
    RecitationRange? recitedRange,
    String? idempotencyKey,
  }) {
    completedRanges.add(recitedRange);
    return updateEntryStatus(
      token: token,
      sessionId: sessionId,
      liveSessionId: liveSessionId,
      entryId: entryId,
      status: 'completed',
      expectedEntryVersion: expectedEntryVersion,
      idempotencyKey: idempotencyKey,
    );
  }

  @override
  Future<QueueEntry> correctEntry({
    required String token,
    required String sessionId,
    required String liveSessionId,
    required String entryId,
    required int expectedEntryVersion,
    String? grade,
    String? notes,
    bool includeNotes = false,
    String? idempotencyKey,
  }) async {
    correctedGrade = grade;
    correctedNotes = includeNotes ? notes : null;
    final entry = _entries.singleWhere((entry) => entry.id == entryId);
    return QueueEntry.fromJson({
      'id': entry.id,
      'student_id': entry.studentId,
      'student_name': entry.studentName,
      'position': entry.position,
      'status': entry.status,
      'grade': grade,
      'grade_notes': notes,
      'version': entry.version + 1,
    });
  }

  QueueState _snapshot() => QueueState.fromJson({
        'session_id': _liveSessionId,
        'round_id': 'round-$_roundNumber',
        'round_number': _roundNumber,
        'round_type': 'revision',
        'lifecycle': preparedMode ? 'prepared' : 'active',
        ..._range.toJson(),
        'grading_required': _grading,
        'selected_entry_id': _selectedEntryId,
        'version': _queueVersion,
        'policy': {
          'population': 'present_at_activation',
          'unfinished_finalization': 'mark_unfinished_skipped',
          'opt_out': optOutPolicy,
          'grade_visibility': 'managers_and_student',
          'grade_correction': 'audited_any_time',
          'version': policyVersion,
        },
        'preorder': preparedMode
            ? [
                for (var index = 0; index < preorder.length; index++)
                  {
                    'student_id': preorder[index],
                    'student_name': preorder[index] == 'student-1'
                        ? 'Student A'
                        : 'Student B',
                    'position': index + 1,
                  },
              ]
            : const [],
        'entries': (preparedMode ? const <_BackendEntry>[] : _entries)
            .map((entry) => {
                  'id': entry.id,
                  'student_id': entry.studentId,
                  'student_name': entry.studentName,
                  'position': entry.position,
                  'status': entry.status,
                  'grade': entry.grade,
                  'grade_notes': entry.gradeNotes,
                  'version': entry.version,
                })
            .toList(growable: false),
      });
}

class _BackendEntry {
  const _BackendEntry(
    this.id,
    this.studentId,
    this.studentName,
    this.position,
    this.status,
    this.version, {
    this.grade,
    this.gradeNotes,
  });

  final String id;
  final String studentId;
  final String studentName;
  final int position;
  final String status;
  final int version;
  final String? grade;
  final String? gradeNotes;

  _BackendEntry copyWith({
    String? status,
    int? position,
    int? version,
    String? grade,
    String? gradeNotes,
  }) =>
      _BackendEntry(
        id,
        studentId,
        studentName,
        position ?? this.position,
        status ?? this.status,
        version ?? this.version,
        grade: grade ?? this.grade,
        gradeNotes: gradeNotes ?? this.gradeNotes,
      );
}

class _QueueFlowSessionApi extends SessionApiClient {
  _QueueFlowSessionApi() : super(Dio());

  int participantsCalls = 0;

  @override
  Future<SessionConnection> join({
    required String token,
    required String sessionId,
    required String liveSessionId,
  }) async =>
      _connection;

  @override
  Future<List<SessionParticipant>> participants({
    required String token,
    required String sessionId,
    required String liveSessionId,
  }) async {
    participantsCalls++;
    return const [
      SessionParticipant(
        userId: 'student-1',
        displayName: 'Student A',
        role: CircleRole.student,
        isCurrentlyPresent: true,
      ),
    ];
  }

  @override
  Future<SessionModel> end({
    required String token,
    required String sessionId,
    required String liveSessionId,
  }) async =>
      const SessionModel(
        id: _liveSessionId,
        circleId: 'circle-1',
        status: 'ended',
        mediaMode: 'audio',
        participantCount: 0,
        isLocked: false,
      );
}

final _connection = SessionConnection(
  session: const SessionModel(
    id: _liveSessionId,
    circleId: 'circle-1',
    status: 'active',
    mediaMode: 'audio',
    participantCount: 2,
    isLocked: false,
  ),
  mediaConnection: MediaConnection(
    endpoint: 'wss://media.example',
    credential: 'short-lived-credential',
    expiresAt: DateTime.utc(2026, 9, 1),
  ),
  isModerator: true,
);

class _RecordingMediaSession implements MediaSession {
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

  MediaConnection? connectedRoom;

  @override
  Future<void> connect(MediaConnection connection) async {
    connectedRoom = connection;
  }

  @override
  Future<void> disconnect() async {}

  @override
  Future<void> setMicrophoneEnabled(bool enabled) async {}
}

class _GrantedMicrophonePermission implements MicrophonePermission {
  @override
  Future<MicrophoneAccess> request() async => MicrophoneAccess.granted;

  @override
  Future<void> openSettings() async {}
}

class _StudentMediaSession implements MediaSession {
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

  int microphoneCommands = 0;
  MediaConnection? connectedRoom;

  @override
  Future<void> connect(MediaConnection connection) async {
    connectedRoom = connection;
  }

  @override
  Future<void> disconnect() async {}

  @override
  Future<void> setMicrophoneEnabled(bool enabled) async {
    microphoneCommands++;
    microphoneEnabled.value = enabled;
  }
}

class _StreamingRealtimeClient implements RealtimeSessionClient {
  StreamController<RealtimeSessionEvent>? _events;
  int sessionEventsCalls = 0;

  Future<void> disconnect() => _events?.close() ?? Future.value();

  @override
  Stream<RealtimeSessionEvent> sessionEvents(
    String liveSessionId, {
    required String token,
    required String backendSessionId,
  }) {
    sessionEventsCalls++;
    _events = StreamController<RealtimeSessionEvent>.broadcast(sync: true);
    return _events!.stream;
  }

  @override
  Future<void> dispose() => disconnect();

  @override
  Future<void> lowerHand(String liveSessionId) async {}

  @override
  Future<void> raiseHand(String liveSessionId) async {}
}

class _StudentRoomFixture {
  _StudentRoomFixture()
      : media = _StudentMediaSession(),
        realtime = _StreamingRealtimeClient() {
    // The room must use the same dedicated media and realtime instances that
    // this fixture observes; queue actions are not injected into it.
    room = SessionRoomController(
      _StudentSessionApi(),
      () async => (token: 'student-token', sessionId: 'student-session'),
      media,
      realtime: realtime,
      microphonePermission: _GrantedMicrophonePermission(),
    );
  }

  final _StudentMediaSession media;
  final _StreamingRealtimeClient realtime;
  late final SessionRoomController room;

  void dispose() {
    room.dispose();
  }
}

class _StudentSessionApi extends SessionApiClient {
  _StudentSessionApi() : super(Dio());

  @override
  Future<SessionConnection> join({
    required String token,
    required String sessionId,
    required String liveSessionId,
  }) async =>
      SessionConnection(
        session: const SessionModel(
          id: _liveSessionId,
          circleId: 'circle-1',
          status: 'active',
          mediaMode: 'audio',
          participantCount: 1,
          isLocked: false,
        ),
        mediaConnection: MediaConnection(
          endpoint: 'wss://student-media.example',
          credential: 'student-short-lived-credential',
          expiresAt: DateTime.utc(2026, 9, 1),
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
