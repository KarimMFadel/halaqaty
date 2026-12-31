import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/features/sessions/application/media_session.dart';
import 'package:halaqaty_mobile/features/sessions/application/queue_controller.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/data/queue_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/data/realtime_session_client.dart';
import 'package:halaqaty_mobile/features/sessions/data/session_api_client.dart';

const _liveSessionId = 'live-session-1';

void main() {
  test('initial snapshot failure blocks manager action until event refresh',
      () async {
    final realtime = _FakeRealtimeClient();
    final queueApi = _FakeQueueApiClient([_queueState(version: 1)])
      ..failedGetQueueCalls.add(1);
    final controller = _queueController(queueApi, realtime);
    addTearDown(controller.dispose);

    await controller.connect(_liveSessionId);
    expect(controller.state.status, QueueControllerStatus.error);
    expect(controller.state.queue, isNull);
    expect(controller.state.errorMessage, contains('snapshot failed'));
    await controller.advance();
    expect(queueApi.advanceCalls, 0);

    realtime.emit(const QueueChangeEvent(
      sessionId: _liveSessionId,
      eventId: 'recovery-event',
      version: 1,
      type: 'queue.advanced',
    ));
    await Future<void>.delayed(Duration.zero);

    expect(controller.state.status, QueueControllerStatus.ready);
    expect(controller.state.errorMessage, isNull);
    expect(controller.state.queue?.version, 1);
    await controller.advance();
    expect(queueApi.advanceCalls, 1);
  });

  test('failed gap refresh retains snapshot and later event refresh recovers',
      () async {
    final realtime = _FakeRealtimeClient();
    final queueApi = _FakeQueueApiClient([
      _queueState(version: 1),
      _queueState(version: 2),
      _queueState(version: 3),
    ])
      ..failedGetQueueCalls.add(2);
    final controller = _queueController(queueApi, realtime);
    addTearDown(controller.dispose);
    await controller.connect(_liveSessionId);

    realtime.emit(QueueStateEvent(
      sessionId: _liveSessionId,
      eventId: 'gap',
      queue: _queueState(version: 3),
    ));
    await Future<void>.delayed(Duration.zero);
    expect(controller.state.status, QueueControllerStatus.error);
    expect(controller.state.queue?.version, 1);

    realtime.emit(const QueueChangeEvent(
      sessionId: _liveSessionId,
      eventId: 'recovery',
      version: 3,
      type: 'queue.advanced',
    ));
    await Future<void>.delayed(Duration.zero);
    expect(controller.state.status, QueueControllerStatus.ready);
    expect(controller.state.errorMessage, isNull);
    expect(controller.state.queue?.version, 3);
  });

  test('manager advance after failed refresh sends retained snapshot version',
      () async {
    final realtime = _FakeRealtimeClient();
    final queueApi = _FakeQueueApiClient([_queueState(version: 1)])
      ..failedGetQueueCalls.add(2)
      ..advanceFailure = StateError('advance failed');
    final controller = _queueController(queueApi, realtime);
    addTearDown(controller.dispose);
    await controller.connect(_liveSessionId);

    realtime.emit(QueueStateEvent(
      sessionId: _liveSessionId,
      eventId: 'gap',
      queue: _queueState(version: 3),
    ));
    await Future<void>.delayed(Duration.zero);
    expect(controller.state.status, QueueControllerStatus.error);
    expect(controller.state.queue?.version, 1);

    await controller.advance();
    expect(queueApi.advanceCalls, 1);
    expect(queueApi.lastAdvanceVersion, 1);
  });

  test('connect loads the authoritative queue snapshot', () async {
    final queueApi = _FakeQueueApiClient([_queueState(version: 1)]);
    final controller = _queueController(queueApi, _FakeRealtimeClient());
    addTearDown(controller.dispose);

    await controller.connect(_liveSessionId);

    expect(controller.state.status, QueueControllerStatus.ready);
    expect(controller.state.queue?.version, 1);
    expect(controller.state.queue?.entries.single.status, 'waiting');
    expect(queueApi.getQueueCalls, 1);
  });

  test('a session without a round is ready, and its first round can start',
      () async {
    final queueApi = _FakeQueueApiClient([_queueState(version: 1)])
      ..hasRound = false;
    final controller = _queueController(queueApi, _FakeRealtimeClient());
    addTearDown(controller.dispose);

    await controller.connect(_liveSessionId);
    expect(controller.state.status, QueueControllerStatus.ready);
    expect(controller.state.errorMessage, isNull);
    expect(controller.state.queue, isNull);

    await controller.prepareRound(
        roundType: 'revision',
        range: (surahId: 1, fromAyah: 1, toSurahId: 1, toAyah: 7),
        gradingRequired: false);
    expect(controller.state.queue?.version, 1);
  });

  test('a round prepared behind the current one is announced, not shown',
      () async {
    final queueApi = _FakeQueueApiClient([_queueState(version: 3)])
      ..preparedRound = _queueState(
          version: 1,
          roundId: 'round-2',
          roundNumber: 2,
          lifecycle: 'prepared');
    final controller = _queueController(queueApi, _FakeRealtimeClient());
    addTearDown(controller.dispose);
    await controller.connect(_liveSessionId);

    await _prepare(controller);

    expect(controller.state.queue?.roundId, 'round-1');
    expect(controller.state.preparedRoundNumber, 2);

    controller.handleRealtimeEvent(QueueStateEvent(
      sessionId: _liveSessionId,
      eventId: 'round-2-active',
      queue: _queueState(version: 2, roundId: 'round-2', roundNumber: 2),
    ));
    expect(controller.state.preparedRoundNumber, isNull);
  });

  test(
      'a prepared round never replaces the current one when reading back fails',
      () async {
    final queueApi = _FakeQueueApiClient([_queueState(version: 3)])
      ..failedGetQueueCalls.add(2)
      ..preparedRound = _queueState(
          version: 1,
          roundId: 'round-2',
          roundNumber: 2,
          lifecycle: 'prepared');
    final controller = _queueController(queueApi, _FakeRealtimeClient());
    addTearDown(controller.dispose);
    await controller.connect(_liveSessionId);

    await _prepare(controller);

    expect(controller.state.queue?.roundId, 'round-1');
    expect(controller.state.actionErrorMessage, isNull);
  });

  group('F-020 T026: finishing a round and following rounds', () {
    test('finishing names the round and shows the one that started', () async {
      final queueApi = _FakeQueueApiClient([_queueState(version: 3)])
        ..finishResult =
            _queueState(version: 1, roundId: 'round-2', roundNumber: 2);
      final controller = _queueController(queueApi, _FakeRealtimeClient());
      addTearDown(controller.dispose);
      await controller.connect(_liveSessionId);

      await controller.finishRound();

      expect(queueApi.finishes.single.roundId, 'round-1');
      expect(queueApi.finishes.single.version, 3);
      expect(controller.state.queue?.roundId, 'round-2');
      expect(controller.state.queue?.version, 1);
    });

    test('a retried finish reuses its key, a new finish gets a new one',
        () async {
      final queueApi = _FakeQueueApiClient([_queueState(version: 3)])
        ..finishFailure = DioException(
            requestOptions: RequestOptions(),
            type: DioExceptionType.connectionError)
        ..finishResult = _queueState(version: 4, lifecycle: 'finalized');
      final controller = _queueController(queueApi, _FakeRealtimeClient());
      addTearDown(controller.dispose);
      await controller.connect(_liveSessionId);

      await controller.finishRound();
      expect(controller.state.actionErrorMessage, isNotNull);
      queueApi.finishFailure = null;
      await controller.finishRound();
      expect(queueApi.finishes[0].key, queueApi.finishes[1].key);

      controller.handleRealtimeEvent(QueueStateEvent(
        sessionId: _liveSessionId,
        eventId: 'round-2',
        queue: _queueState(version: 1, roundId: 'round-2', roundNumber: 2),
      ));
      await controller.finishRound();
      expect(queueApi.finishes[2].key, isNot(queueApi.finishes[0].key));
      expect(queueApi.finishes[2].roundId, 'round-2');
    });

    test('a refused finish reads the queue again', () async {
      final queueApi = _FakeQueueApiClient([_queueState(version: 3)])
        ..finishFailure = const QueueApiException(
            statusCode: 409, code: 'ERR_STALE_VERSION', message: 'stale');
      final controller = _queueController(queueApi, _FakeRealtimeClient());
      addTearDown(controller.dispose);
      await controller.connect(_liveSessionId);
      final reads = queueApi.getQueueCalls;

      await controller.finishRound();

      expect(queueApi.getQueueCalls, reads + 1);
      expect(controller.state.actionErrorMessage, isNotNull);
    });

    test('an event about a prepared round never replaces the running one',
        () async {
      final queueApi = _FakeQueueApiClient([_queueState(version: 3)]);
      final controller = _queueController(queueApi, _FakeRealtimeClient());
      addTearDown(controller.dispose);
      await controller.connect(_liveSessionId);
      final reads = queueApi.getQueueCalls;

      controller.handleRealtimeEvent(QueueStateEvent(
        sessionId: _liveSessionId,
        eventId: 'prepared-order',
        queue: _queueState(
            version: 2,
            roundId: 'round-2',
            roundNumber: 2,
            lifecycle: 'prepared'),
      ));
      await Future<void>.delayed(Duration.zero);

      expect(controller.state.queue?.roundId, 'round-1');
      expect(queueApi.getQueueCalls, reads + 1);
    });

    test('a prepared-round notice reads the queue even with a lower version',
        () async {
      final queueApi = _FakeQueueApiClient([_queueState(version: 3)]);
      final controller = _queueController(queueApi, _FakeRealtimeClient());
      addTearDown(controller.dispose);
      await controller.connect(_liveSessionId);
      final reads = queueApi.getQueueCalls;

      controller.handleRealtimeEvent(const QueueChangeEvent(
        sessionId: _liveSessionId,
        eventId: 'prepared',
        version: 1,
        type: 'queue.round_prepared',
      ));
      await Future<void>.delayed(Duration.zero);

      expect(queueApi.getQueueCalls, reads + 1);
    });

    test('an older round never replaces a newer running one', () async {
      final controller = _queueController(
          _FakeQueueApiClient([
            _queueState(version: 1, roundId: 'round-2', roundNumber: 2),
          ]),
          _FakeRealtimeClient());
      addTearDown(controller.dispose);
      await controller.connect(_liveSessionId);

      controller.handleRealtimeEvent(QueueStateEvent(
        sessionId: _liveSessionId,
        eventId: 'late-finalized',
        queue: _queueState(version: 9, lifecycle: 'finalized'),
      ));

      expect(controller.state.queue?.roundId, 'round-2');
    });

    test('the next prepared round is read for managers', () {
      final queue = QueueState.fromJson({
        ..._queueStateJson(version: 3),
        'next_prepared_round': {
          'round_id': 'round-2',
          'round_number': 2,
          'round_type': 'revision',
          'version': 2,
          'surah_id': 2,
          'from_ayah': 6,
          'to_ayah': 10,
          'grading_required': true,
          'preorder': [
            {'student_id': 's1', 'student_name': 'A', 'position': 1},
          ],
        },
      });
      expect(queue.nextPrepared?.roundId, 'round-2');
      expect(queue.nextPrepared?.roundNumber, 2);
      expect(queue.nextPrepared?.version, 2);
      expect(queue.nextPrepared?.preorder.single.studentName, 'A');
      expect(_queueState(version: 1).nextPrepared, isNull);
    });
  });

  test('starting and skipping a turn send the statuses the contract names',
      () async {
    final queueApi = _FakeQueueApiClient([_queueState(version: 1)]);
    final controller = _queueController(queueApi, _FakeRealtimeClient());
    addTearDown(controller.dispose);
    await controller.connect(_liveSessionId);
    final entryId = controller.state.queue!.entries.single.id;

    await controller.startEntry(entryId);
    await controller.skipEntry(entryId);

    expect(queueApi.entryStatuses, ['reciting', 'skipped']);
  });

  test('manager command failure is action-local and retains the snapshot',
      () async {
    final queueApi = _FakeQueueApiClient([_queueState(version: 1)])
      ..advanceFailure = StateError('advance failed');
    final controller = _queueController(queueApi, _FakeRealtimeClient());
    addTearDown(controller.dispose);
    await controller.connect(_liveSessionId);

    await controller.advance();

    expect(queueApi.advanceCalls, 1);
    expect(controller.state.status, QueueControllerStatus.ready);
    expect(controller.state.queue?.version, 1);
    expect(controller.state.actionErrorMessage, contains('advance failed'));
  });

  test('complete sends grade and notes and replaces the snapshot', () async {
    final queueApi = _FakeQueueApiClient([
      _queueState(version: 1),
      _queueState(
          version: 2, entries: [_entryJson('entry-1', status: 'completed')]),
    ]);
    final controller = _queueController(queueApi, _FakeRealtimeClient());
    addTearDown(controller.dispose);
    await controller.connect(_liveSessionId);

    await controller.completeEntry(
        entryId: 'entry-1', grade: 'good', notes: 'Well done');

    expect(queueApi.completeCalls, 1);
    expect(queueApi.lastGrade, 'good');
    expect(queueApi.lastNotes, 'Well done');
    expect(controller.state.queue?.entries.single.status, 'completed');
  });

  group('the turn whose next assignment is offered', () {
    Future<QueueController> recited(_FakeQueueApiClient api) async {
      final controller = _queueController(api, _FakeRealtimeClient());
      addTearDown(controller.dispose);
      await controller.connect(_liveSessionId);
      return controller;
    }

    _FakeQueueApiClient api() => _FakeQueueApiClient([
          _queueState(
              version: 1, entries: [_entryJson('entry-1', status: 'reciting')]),
          _queueState(
              version: 2,
              entries: [_entryJson('entry-1', status: 'completed')]),
        ]);

    test('is the one completed here, until the offer closes', () async {
      final controller = await recited(api());
      final entry = controller.state.queue!.entries.single;
      await controller.completeEntry(entryId: 'entry-1', grade: 'good');
      expect(controller.state.completedTurn, (
        studentId: entry.studentId,
        studentName: entry.studentName,
        roundType: controller.state.queue!.roundType,
        grade: 'good',
      ));
      controller.closeCompletedTurn();
      expect(controller.state.completedTurn, isNull);
    });

    test('is none when completing failed', () async {
      final controller =
          await recited(api()..completeFailure = StateError('offline'));
      await controller.completeEntry(entryId: 'entry-1', grade: 'good');
      expect(controller.state.completedTurn, isNull);
    });

    test('is none after leaving meanwhile', () async {
      final controller = await recited(api());
      final completing =
          controller.completeEntry(entryId: 'entry-1', grade: 'good');
      await controller.leave();
      await completing;
      expect(controller.state.completedTurn, isNull);
    });
  });

  test('correction refreshes the authoritative queue snapshot', () async {
    final queueApi = _FakeQueueApiClient([
      _queueState(
          version: 1, entries: [_entryJson('entry-1', status: 'completed')]),
      _queueState(
          version: 2, entries: [_entryJson('entry-1', status: 'completed')]),
    ]);
    final controller = _queueController(queueApi, _FakeRealtimeClient());
    addTearDown(controller.dispose);
    await controller.connect(_liveSessionId);

    await controller.correctGrade(entryId: 'entry-1', grade: 'excellent');

    expect(queueApi.correctCalls, 1);
    expect(queueApi.lastGrade, 'excellent');
    expect(controller.state.status, QueueControllerStatus.ready);
    expect(queueApi.getQueueCalls, 2);
  });

  test('deduplicates duplicate queue events by event_id', () async {
    final realtime = _FakeRealtimeClient();
    final controller = _queueController(
      _FakeQueueApiClient([_queueState(version: 1)]),
      realtime,
    );
    addTearDown(controller.dispose);
    await controller.connect(_liveSessionId);

    realtime.emit(QueueStateEvent(
      sessionId: _liveSessionId,
      eventId: 'event-2',
      queue: _queueState(version: 2),
    ));
    realtime.emit(QueueStateEvent(
      sessionId: _liveSessionId,
      eventId: 'event-2',
      queue: _queueState(version: 3),
    ));

    expect(controller.state.queue?.version, 2);
  });

  test('ignores a stale queue event with a new event_id', () async {
    final realtime = _FakeRealtimeClient();
    final controller = _queueController(
      _FakeQueueApiClient([_queueState(version: 2)]),
      realtime,
    );
    addTearDown(controller.dispose);
    await controller.connect(_liveSessionId);

    realtime.emit(QueueStateEvent(
      sessionId: _liveSessionId,
      eventId: 'stale-event',
      queue: _queueState(version: 1),
    ));

    expect(controller.state.queue?.version, 2);
  });

  test('re-fetches the current queue after a version gap', () async {
    final realtime = _FakeRealtimeClient();
    final queueApi = _FakeQueueApiClient([
      _queueState(version: 1),
      _queueState(version: 3),
    ]);
    final controller = _queueController(queueApi, realtime);
    addTearDown(controller.dispose);
    await controller.connect(_liveSessionId);

    realtime.emit(QueueStateEvent(
      sessionId: _liveSessionId,
      eventId: 'gap-event',
      queue: _queueState(version: 3),
    ));
    await Future<void>.delayed(Duration.zero);

    expect(queueApi.getQueueCalls, 2);
    expect(controller.state.queue?.version, 3);
  });

  test('re-fetches the current queue after queue.policy_changed', () async {
    final realtime = _FakeRealtimeClient();
    final queueApi = _FakeQueueApiClient([
      _queueState(version: 1, policyVersion: 1),
      _queueState(version: 2, policyVersion: 2),
    ]);
    final controller = _queueController(queueApi, realtime);
    addTearDown(controller.dispose);
    await controller.connect(_liveSessionId);

    realtime.emit(const QueuePolicyChangedEvent(
      sessionId: _liveSessionId,
      eventId: 'policy-event',
      policyVersion: 2,
    ));
    await Future<void>.delayed(Duration.zero);

    expect(queueApi.getQueueCalls, 2);
    expect(controller.state.queue?.version, 2);
    expect(controller.state.queue?.policy.version, 2);
  });

  test('F-005 session end remains usable after a queue command failure',
      () async {
    final realtime = _FakeRealtimeClient();
    final queueApi = _FakeQueueApiClient([_queueState(version: 1)])
      ..advanceFailure = StateError('advance failed');
    final queueController = _queueController(queueApi, realtime);
    final sessionApi = _FakeSessionApi();
    final roomController = SessionRoomController(
      sessionApi,
      () async => (token: 'token', sessionId: 'backend-session'),
      _NoopMediaSession(),
      realtime: realtime,
      isModerator: true,
      queue: queueController,
    );
    addTearDown(queueController.dispose);
    addTearDown(roomController.dispose);
    await roomController.join(_liveSessionId);

    await queueController.advance();
    await roomController.endSession();

    expect(
        queueController.state.actionErrorMessage, contains('advance failed'));
    expect(sessionApi.endCalls, 1);
    expect(roomController.state.status, SessionRoomStatus.ended);
    expect(queueController.state.status, QueueControllerStatus.ended);

    realtime.emit(QueueStateEvent(
      sessionId: _liveSessionId,
      eventId: 'late-queue-state',
      queue: _queueState(version: 2),
    ));
    expect(queueController.state.status, QueueControllerStatus.ended);
  });

  test('session lifecycle refreshes queue without a second realtime stream',
      () async {
    final realtime = _FakeRealtimeClient();
    final queueApi = _FakeQueueApiClient([
      _queueState(version: 1),
      _queueState(version: 2),
    ]);
    final queueController = _queueController(queueApi, realtime);
    final roomController = SessionRoomController(
      _FakeSessionApi(),
      () async => (token: 'token', sessionId: 'backend-session'),
      _NoopMediaSession(),
      realtime: realtime,
      isModerator: true,
      queue: queueController,
    );
    addTearDown(queueController.dispose);
    addTearDown(roomController.dispose);

    await roomController.join(_liveSessionId);

    expect(queueController.state.queue?.version, 1);
    expect(realtime.sessionEventsCalls, 1);

    await roomController.retry();

    expect(queueController.state.queue?.version, 2);
    expect(realtime.sessionEventsCalls, 2);

    await roomController.leave();
    expect(queueController.state.status, QueueControllerStatus.idle);
  });

  group('T045 (US2): duplicate, out-of-order, and unknown events', () {
    test('applies a duplicated queue change event only once', () async {
      final realtime = _FakeRealtimeClient();
      final queueApi = _FakeQueueApiClient([
        _queueState(version: 1),
        _queueState(version: 2),
      ]);
      final controller = _queueController(queueApi, realtime);
      addTearDown(controller.dispose);
      await controller.connect(_liveSessionId);

      realtime.emit(const QueueChangeEvent(
        sessionId: _liveSessionId,
        eventId: 'duplicate-advanced',
        version: 2,
        type: 'queue.advanced',
      ));
      realtime.emit(const QueueChangeEvent(
        sessionId: _liveSessionId,
        eventId: 'duplicate-advanced',
        version: 2,
        type: 'queue.advanced',
      ));
      await Future<void>.delayed(Duration.zero);

      expect(queueApi.getQueueCalls, 2); // connect + one refresh, never two
      expect(controller.state.queue?.version, 2);
    });

    test('ignores an out-of-order queue change event with a stale version',
        () async {
      final realtime = _FakeRealtimeClient();
      final queueApi = _FakeQueueApiClient([_queueState(version: 2)]);
      final controller = _queueController(queueApi, realtime);
      addTearDown(controller.dispose);
      await controller.connect(_liveSessionId);

      realtime.emit(const QueueChangeEvent(
        sessionId: _liveSessionId,
        eventId: 'stale-entry-update',
        version: 1,
        type: 'queue.entry_updated',
      ));
      await Future<void>.delayed(Duration.zero);

      expect(queueApi.getQueueCalls, 1);
      expect(controller.state.queue?.version, 2);
      expect(controller.state.status, QueueControllerStatus.ready);
    });

    test('ignores an unknown event type without crashing or corrupting state',
        () async {
      final realtime = _FakeRealtimeClient();
      final queueApi = _FakeQueueApiClient([_queueState(version: 1)]);
      final controller = _queueController(queueApi, realtime);
      addTearDown(controller.dispose);
      await controller.connect(_liveSessionId);

      realtime.emit(const _UnknownRealtimeEvent());
      await Future<void>.delayed(Duration.zero);

      expect(queueApi.getQueueCalls, 1);
      expect(controller.state.status, QueueControllerStatus.ready);
      expect(controller.state.queue?.version, 1);
    });

    test('re-fetches on an unrecognized queue event type with a fresh version',
        () async {
      final realtime = _FakeRealtimeClient();
      final queueApi = _FakeQueueApiClient([
        _queueState(version: 1),
        _queueState(version: 2),
      ]);
      final controller = _queueController(queueApi, realtime);
      addTearDown(controller.dispose);
      await controller.connect(_liveSessionId);

      realtime.emit(const QueueChangeEvent(
        sessionId: _liveSessionId,
        eventId: 'future-event',
        version: 2,
        type: 'queue.some_future_event',
      ));
      await Future<void>.delayed(Duration.zero);

      expect(queueApi.getQueueCalls, 2);
      expect(controller.state.queue?.version, 2);
      expect(controller.state.status, QueueControllerStatus.ready);
    });

    test('reconnect replaces projected state with the authoritative snapshot',
        () async {
      final realtime = _FakeRealtimeClient();
      final queueApi = _FakeQueueApiClient([
        _queueState(
          version: 1,
          entries: [_entryJson('entry-1', status: 'waiting')],
        ),
        _queueState(
          version: 3,
          entries: [_entryJson('entry-3', status: 'opted_out')],
        ),
      ]);
      final controller = _queueController(queueApi, realtime);
      addTearDown(controller.dispose);
      await controller.connect(_liveSessionId);

      realtime.emit(QueueStateEvent(
        sessionId: _liveSessionId,
        eventId: 'projected-2',
        queue: _queueState(version: 2, entries: [
          _entryJson('entry-1', status: 'waiting'),
          _entryJson('entry-2', status: 'waiting'),
        ]),
      ));
      expect(controller.state.queue?.entries.length, 2);

      await controller.connect(_liveSessionId);

      // PostgreSQL truth replaces the projected state wholesale.
      expect(queueApi.getQueueCalls, 2);
      expect(controller.state.queue?.version, 3);
      expect(
        controller.state.queue?.entries.map((entry) => entry.id).toList(),
        ['entry-3'],
      );

      // Dedup cache resets on reconnect: the replayed event id applies again.
      realtime.emit(QueueStateEvent(
        sessionId: _liveSessionId,
        eventId: 'projected-2',
        queue: _queueState(
          version: 4,
          entries: [_entryJson('entry-3', status: 'opted_out')],
        ),
      ));
      expect(controller.state.queue?.version, 4);
    });

    test('a new-round snapshot replaces a higher-version previous round',
        () async {
      final controller = _queueController(
        _FakeQueueApiClient([_queueState(version: 5)]),
        _FakeRealtimeClient(),
      );
      addTearDown(controller.dispose);
      await controller.connect(_liveSessionId);

      controller.handleRealtimeEvent(QueueStateEvent(
        sessionId: _liveSessionId,
        eventId: 'new-round-state',
        queue: _queueState(version: 1, roundId: 'round-2'),
      ));

      expect(controller.state.queue?.roundId, 'round-2');
      expect(controller.state.queue?.version, 1);
    });
  });

  group('T059 (US3): grading and finalization', () {
    test('completes a reciting entry with grade and optional note', () async {
      final queueApi = _FakeQueueApiClient([
        _queueState(
            version: 1,
            entries: [_entryJson('entry-1', status: 'reciting', version: 2)]),
        _queueState(version: 2, entries: [
          _entryJson('entry-1',
              status: 'completed',
              version: 3,
              grade: 'good',
              gradeNotes: 'clear')
        ]),
      ]);
      final controller =
          _queueController(queueApi, _FakeRealtimeClient(), isManager: true);
      addTearDown(controller.dispose);
      await controller.connect(_liveSessionId, listenRealtime: false);

      await controller.completeQueueEntry('entry-1',
          grade: 'good', notes: 'clear');

      expect(queueApi.completeCalls, 1);
      expect(queueApi.lastGrade, 'good');
      expect(queueApi.lastNotes, 'clear');
      expect(controller.state.queue?.entries.single.status, 'completed');
    });

    test('corrects only the note without losing the current grade', () async {
      final queueApi = _FakeQueueApiClient([
        _queueState(version: 1, entries: [
          _entryJson('entry-1',
              status: 'completed', version: 2, grade: 'good', gradeNotes: 'old')
        ]),
        _queueState(version: 2, entries: [
          _entryJson('entry-1',
              status: 'completed', version: 3, grade: 'good', gradeNotes: 'new')
        ]),
      ]);
      final controller =
          _queueController(queueApi, _FakeRealtimeClient(), isManager: true);
      addTearDown(controller.dispose);
      await controller.connect(_liveSessionId, listenRealtime: false);

      await controller.correctQueueEntry('entry-1', notes: 'new');

      expect(queueApi.correctCalls, 1);
      expect(queueApi.lastCorrectGrade, isNull);
      expect(queueApi.lastCorrectNotes, 'new');
      expect(controller.state.queue?.entries.single.grade, 'good');
    });

    test('keeps the queue action-local when grading fails', () async {
      final queueApi = _FakeQueueApiClient([_queueState(version: 1)])
        ..completeFailure = StateError('grade failed');
      final controller =
          _queueController(queueApi, _FakeRealtimeClient(), isManager: true);
      addTearDown(controller.dispose);
      await controller.connect(_liveSessionId, listenRealtime: false);

      await controller.completeQueueEntry('entry-1', grade: 'good');

      expect(controller.state.queue?.version, 1);
      expect(controller.state.actionErrorMessage, contains('grade failed'));
    });

    test('completes a grading-optional entry without a grade', () async {
      final queueApi = _FakeQueueApiClient([
        _queueState(
            version: 1,
            entries: [_entryJson('entry-1', status: 'reciting', version: 2)]),
        _queueState(
            version: 2,
            entries: [_entryJson('entry-1', status: 'completed', version: 3)]),
      ]);
      final controller =
          _queueController(queueApi, _FakeRealtimeClient(), isManager: true);
      addTearDown(controller.dispose);
      await controller.connect(_liveSessionId, listenRealtime: false);

      await controller.completeQueueEntry('entry-1');

      expect(queueApi.completeCalls, 1);
      expect(queueApi.lastGrade, isNull);
    });
  });

  group('T045 (US2): student opt-out command', () {
    test(
        'approval_required submits a pending request and keeps the entry '
        'waiting', () async {
      final queueApi = _FakeQueueApiClient([_queueState(version: 1)])
        ..optOutResult = _optOutResult(
          requestStatus: 'pending',
          entryStatus: 'waiting',
        );
      final controller =
          _queueController(queueApi, _FakeRealtimeClient(), isManager: false);
      addTearDown(controller.dispose);
      await controller.connect(_liveSessionId);

      await controller.requestOptOut();

      expect(queueApi.optOutCalls, 1);
      expect(controller.state.optOutFeedback, QueueOptOutFeedback.pending);
      expect(controller.state.queue?.entries.single.status, 'waiting');
      expect(controller.state.actionErrorMessage, isNull);
    });

    test('approved realtime update resolves pending student feedback',
        () async {
      final realtime = _FakeRealtimeClient();
      final queueApi = _FakeQueueApiClient([
        _queueState(version: 1),
        _queueState(version: 2),
        _queueState(
          version: 2,
          entries: [_entryJson('entry-1', status: 'opted_out', version: 2)],
        ),
      ])
        ..optOutResult = _optOutResult(
          requestStatus: 'pending',
          entryStatus: 'waiting',
        );
      final controller = _queueController(queueApi, realtime, isManager: false);
      addTearDown(controller.dispose);
      await controller.connect(_liveSessionId);
      await controller.requestOptOut();

      realtime.emit(const QueueChangeEvent(
        sessionId: _liveSessionId,
        eventId: 'opt-out-approved',
        version: 2,
        type: 'queue.entry_updated',
      ));
      await Future<void>.delayed(Duration.zero);

      expect(controller.state.queue?.entries.single.status, 'opted_out');
      expect(controller.state.optOutFeedback, QueueOptOutFeedback.approved);
    });

    test('a student learns that the teacher kept the turn', () async {
      final realtime = _FakeRealtimeClient();
      final queueApi = _FakeQueueApiClient([
        _queueState(
            version: 1, entries: [_entryJson('entry-1', optOut: 'pending')]),
        _queueState(
            version: 1, entries: [_entryJson('entry-1', optOut: 'declined')]),
      ]);
      final controller = _queueController(queueApi, realtime, isManager: false);
      addTearDown(controller.dispose);
      await controller.connect(_liveSessionId);
      expect(controller.state.optOutFeedback, QueueOptOutFeedback.pending,
          reason: 'a request sent before reopening the room is still shown');

      realtime.emit(const QueueChangeEvent(
        sessionId: _liveSessionId,
        eventId: 'declined',
        version: 1,
        type: 'queue.opt_out_declined',
      ));
      await Future<void>.delayed(Duration.zero);

      expect(controller.state.optOutFeedback, QueueOptOutFeedback.declined);
    });

    for (final (approve, decision) in [
      (true, 'approved'),
      (false, 'declined'),
    ]) {
      test('a manager who joined late answers a request: $decision', () async {
        final queueApi = _FakeQueueApiClient([
          _queueState(
              version: 1,
              entries: [_entryJson('entry-1', version: 4, optOut: 'pending')]),
          _queueState(version: 2),
        ]);
        final controller = _queueController(queueApi, _FakeRealtimeClient());
        addTearDown(controller.dispose);
        await controller.connect(_liveSessionId);

        final answer = controller.answerOptOut('entry-1', approve: approve);
        expect(controller.state.isAnsweringOptOut, isTrue);
        await answer;

        expect(queueApi.decisions, [('request-1', decision, 4)]);
        expect(controller.state.isAnsweringOptOut, isFalse);
        expect(controller.state.queue?.version, 2);
        expect(controller.state.optOutFeedback, isNull);
      });
    }

    test('a refused answer is reported and the queue is read again', () async {
      final queueApi = _FakeQueueApiClient([
        _queueState(
            version: 1, entries: [_entryJson('entry-1', optOut: 'pending')]),
        _queueState(version: 2),
      ])
        ..decisionFailure = const QueueApiException(
            statusCode: 409, code: 'ERR_CONFLICT', message: 'decided');
      final controller = _queueController(queueApi, _FakeRealtimeClient());
      addTearDown(controller.dispose);
      await controller.connect(_liveSessionId);

      await controller.answerOptOut('entry-1', approve: true);

      expect(controller.state.queue?.version, 2);
      expect(controller.state.isAnsweringOptOut, isFalse);
      expect(controller.state.actionErrorMessage, isNotNull);
    });

    test('a request in a snapshot of the same version is shown', () async {
      final realtime = _FakeRealtimeClient();
      final controller = _queueController(
          _FakeQueueApiClient([_queueState(version: 1)]), realtime);
      addTearDown(controller.dispose);
      await controller.connect(_liveSessionId);

      realtime.emit(QueueStateEvent(
        sessionId: _liveSessionId,
        eventId: 'subscribed',
        queue: _queueState(
            version: 1, entries: [_entryJson('entry-1', optOut: 'pending')]),
      ));

      expect(controller.state.queue?.entries.single.optOutRequest?.status,
          'pending');
    });

    test('feedback about an earlier round does not carry to the next one',
        () async {
      final realtime = _FakeRealtimeClient();
      final queueApi = _FakeQueueApiClient([_queueState(version: 1)])
        ..optOutResult = _optOutResult(
          requestStatus: 'pending',
          entryStatus: 'waiting',
        );
      final controller = _queueController(queueApi, realtime, isManager: false);
      addTearDown(controller.dispose);
      await controller.connect(_liveSessionId);
      await controller.requestOptOut();
      expect(controller.state.optOutFeedback, QueueOptOutFeedback.pending);

      realtime.emit(QueueStateEvent(
        sessionId: _liveSessionId,
        eventId: 'round-2',
        queue: _queueState(
            version: 1, roundId: 'round-2', entries: [_entryJson('entry-9')]),
      ));

      expect(controller.state.optOutFeedback, isNull);
    });

    test('an older request refresh cannot overwrite realtime approval',
        () async {
      final realtime = _FakeRealtimeClient();
      final blockedRefresh = Completer<void>();
      final queueApi = _FakeQueueApiClient([
        _queueState(version: 1),
        _queueState(version: 2),
        _queueState(
          version: 2,
          entries: [_entryJson('entry-1', status: 'opted_out', version: 2)],
        ),
      ])
        ..optOutResult = _optOutResult(
          requestStatus: 'pending',
          entryStatus: 'waiting',
        )
        ..blockedGetQueueCall = 2
        ..getQueueBlock = blockedRefresh;
      final controller = _queueController(queueApi, realtime, isManager: false);
      addTearDown(controller.dispose);
      await controller.connect(_liveSessionId);

      final request = controller.requestOptOut();
      while (queueApi.getQueueCalls < 2) {
        await Future<void>.delayed(Duration.zero);
      }
      realtime.emit(const QueueChangeEvent(
        sessionId: _liveSessionId,
        eventId: 'approval-during-refresh',
        version: 2,
        type: 'queue.entry_updated',
      ));
      await Future<void>.delayed(Duration.zero);
      blockedRefresh.complete();
      await request;

      expect(controller.state.queue?.entries.single.status, 'opted_out');
      expect(controller.state.optOutFeedback, QueueOptOutFeedback.approved);
    });

    test('a declined request keeps the entry waiting', () async {
      final queueApi = _FakeQueueApiClient([_queueState(version: 1)])
        ..optOutResult = _optOutResult(
          requestStatus: 'declined',
          entryStatus: 'waiting',
        );
      final controller =
          _queueController(queueApi, _FakeRealtimeClient(), isManager: false);
      addTearDown(controller.dispose);
      await controller.connect(_liveSessionId);

      await controller.requestOptOut();

      expect(queueApi.optOutCalls, 1);
      expect(controller.state.optOutFeedback, QueueOptOutFeedback.declined);
      expect(controller.state.queue?.entries.single.status, 'waiting');
    });

    test('an approved request opts the entry out of the round', () async {
      final queueApi = _FakeQueueApiClient([
        _queueState(version: 1),
        _queueState(
          version: 2,
          entries: [_entryJson('entry-1', status: 'opted_out')],
        ),
      ])
        ..optOutResult = _optOutResult(
          requestStatus: 'approved',
          entryStatus: 'opted_out',
        );
      final controller =
          _queueController(queueApi, _FakeRealtimeClient(), isManager: false);
      addTearDown(controller.dispose);
      await controller.connect(_liveSessionId);

      await controller.requestOptOut();

      expect(queueApi.optOutCalls, 1);
      expect(controller.state.optOutFeedback, QueueOptOutFeedback.approved);
      expect(controller.state.queue?.entries.single.status, 'opted_out');
    });

    test('auto_approve applies immediately without a pending state', () async {
      final queueApi = _FakeQueueApiClient([
        _queueState(version: 1, optOutPolicy: 'auto_approve'),
        _queueState(
          version: 2,
          optOutPolicy: 'auto_approve',
          entries: [_entryJson('entry-1', status: 'opted_out')],
        ),
      ])
        ..optOutResult = _optOutResult(
          requestStatus: 'approved',
          entryStatus: 'opted_out',
        );
      final controller =
          _queueController(queueApi, _FakeRealtimeClient(), isManager: false);
      addTearDown(controller.dispose);
      await controller.connect(_liveSessionId);

      await controller.requestOptOut();

      expect(queueApi.optOutCalls, 1);
      expect(
        controller.state.optOutFeedback,
        QueueOptOutFeedback.autoApproved,
      );
      expect(controller.state.queue?.entries.single.status, 'opted_out');
      expect(queueApi.getQueueCalls, 2);
    });

    test('manager controllers never issue the student-only opt-out command',
        () async {
      final queueApi = _FakeQueueApiClient([_queueState(version: 1)])
        ..optOutResult = _optOutResult(
          requestStatus: 'pending',
          entryStatus: 'waiting',
        );
      final controller = _queueController(queueApi, _FakeRealtimeClient());
      addTearDown(controller.dispose);
      await controller.connect(_liveSessionId);

      await controller.requestOptOut();

      expect(queueApi.optOutCalls, 0);
      expect(controller.state.optOutFeedback, isNull);
    });

    test('opt-out failure is action-local and retains the snapshot', () async {
      final queueApi = _FakeQueueApiClient([_queueState(version: 1)])
        ..optOutFailure = StateError('opt-out failed');
      final controller =
          _queueController(queueApi, _FakeRealtimeClient(), isManager: false);
      addTearDown(controller.dispose);
      await controller.connect(_liveSessionId);

      await controller.requestOptOut();

      expect(controller.state.optOutFeedback, isNull);
      expect(controller.state.actionErrorMessage, contains('opt-out failed'));
      expect(controller.state.queue?.version, 1);
      expect(controller.state.status, QueueControllerStatus.ready);
    });
  });
}

const _range = (surahId: 1, fromAyah: 1, toSurahId: 1, toAyah: 7);

Future<void> _prepare(QueueController controller) => controller.prepareRound(
    roundType: 'revision', range: _range, gradingRequired: false);

QueueController _queueController(
  QueueApiClient api,
  RealtimeSessionClient realtime, {
  bool isManager = true,
}) =>
    QueueController(
      api,
      () async => (token: 'token', sessionId: 'backend-session'),
      realtime: realtime,
      isManager: isManager,
    );

class _UnknownRealtimeEvent extends RealtimeSessionEvent {
  const _UnknownRealtimeEvent() : super(sessionId: _liveSessionId);
}

class _FakeQueueApiClient extends QueueApiClient {
  _FakeQueueApiClient(this.snapshots) : super(Dio());

  final List<QueueState> snapshots;
  int getQueueCalls = 0;
  bool hasRound = true;
  final entryStatuses = <String>[];

  /// The round a prepare or reset adds; it may wait behind another.
  QueueState? preparedRound;
  final Set<int> failedGetQueueCalls = {};
  int? blockedGetQueueCall;
  Completer<void>? getQueueBlock;
  int advanceCalls = 0;
  int? lastAdvanceVersion;
  Object? advanceFailure;
  int completeCalls = 0;
  Object? completeFailure;
  String? lastGrade;
  String? lastNotes;
  int correctCalls = 0;
  Object? correctFailure;
  String? lastCorrectGrade;
  String? lastCorrectNotes;
  final decisions = <(String, String, int)>[];
  Object? decisionFailure;
  int optOutCalls = 0;
  OptOutResult? optOutResult;
  Object? optOutFailure;

  @override
  Future<QueueState> getQueue({
    required String token,
    required String sessionId,
    required String liveSessionId,
  }) async {
    getQueueCalls++;
    if (!hasRound) {
      throw const QueueApiException(
          statusCode: 404, code: 'ERR_NOT_FOUND', message: 'not found');
    }
    final call = getQueueCalls;
    if (failedGetQueueCalls.contains(call)) throw StateError('snapshot failed');
    if (call == blockedGetQueueCall) await getQueueBlock?.future;
    final snapshotIndex =
        call <= snapshots.length ? call - 1 : snapshots.length - 1;
    return snapshots[snapshotIndex];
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
    entryStatuses.add(status);
    return snapshots.first;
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
  }) async =>
      preparedRound ?? snapshots.first;

  final finishes = <({String roundId, int version, String? key})>[];
  QueueState? finishResult;
  Object? finishFailure;

  @override
  Future<QueueState> finishRound({
    required String token,
    required String sessionId,
    required String liveSessionId,
    required String roundId,
    required int expectedVersion,
    String? idempotencyKey,
  }) async {
    finishes
        .add((roundId: roundId, version: expectedVersion, key: idempotencyKey));
    final failure = finishFailure;
    if (failure != null) throw failure;
    return finishResult ?? snapshots.last;
  }

  @override
  Future<void> decideOptOut({
    required String token,
    required String sessionId,
    required String liveSessionId,
    required String requestId,
    required String decision,
    required int expectedEntryVersion,
  }) async {
    decisions.add((requestId, decision, expectedEntryVersion));
    final failure = decisionFailure;
    if (failure != null) throw failure;
  }

  @override
  Future<OptOutResult> optOut({
    required String token,
    required String sessionId,
    required String liveSessionId,
    String? idempotencyKey,
  }) async {
    optOutCalls++;
    final failure = optOutFailure;
    if (failure != null) throw failure;
    return optOutResult!;
  }

  @override
  Future<QueueState> advance({
    required String token,
    required String sessionId,
    required String liveSessionId,
    required int expectedVersion,
    String? idempotencyKey,
  }) async {
    advanceCalls++;
    lastAdvanceVersion = expectedVersion;
    final failure = advanceFailure;
    if (failure != null) throw failure;
    return snapshots.last;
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
  }) async {
    completeCalls++;
    if (completeFailure != null) throw completeFailure!;
    lastGrade = grade;
    lastNotes = notes;
    return snapshots.last;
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
    correctCalls++;
    if (correctFailure != null) throw correctFailure!;
    lastGrade = grade;
    lastNotes = notes;
    lastCorrectGrade = grade;
    lastCorrectNotes = notes;
    return snapshots.last.entries.single;
  }
}

class _FakeRealtimeClient implements RealtimeSessionClient {
  final StreamController<RealtimeSessionEvent> _events =
      StreamController<RealtimeSessionEvent>.broadcast(sync: true);

  void emit(RealtimeSessionEvent event) => _events.add(event);
  int sessionEventsCalls = 0;

  @override
  Future<void> dispose() => _events.close();

  @override
  Future<void> lowerHand(String liveSessionId) async {}

  @override
  Future<void> raiseHand(String liveSessionId) async {}

  @override
  Stream<RealtimeSessionEvent> sessionEvents(
    String liveSessionId, {
    required String token,
    required String backendSessionId,
  }) {
    sessionEventsCalls++;
    return _events.stream;
  }
}

class _NoopMediaSession implements MediaSession {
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

class _FakeSessionApi extends SessionApiClient {
  _FakeSessionApi() : super(Dio());

  int endCalls = 0;

  @override
  Future<SessionConnection> join({
    required String token,
    required String sessionId,
    required String liveSessionId,
  }) async =>
      _sessionConnection();

  @override
  Future<List<SessionParticipant>> participants({
    required String token,
    required String sessionId,
    required String liveSessionId,
  }) async =>
      const [];

  @override
  Future<SessionModel> end({
    required String token,
    required String sessionId,
    required String liveSessionId,
  }) async {
    endCalls++;
    return _session(status: 'ended');
  }
}

QueueState _queueState({
  required int version,
  String roundId = 'round-1',
  int roundNumber = 1,
  String lifecycle = 'active',
  int policyVersion = 1,
  String optOutPolicy = 'approval_required',
  List<Map<String, dynamic>>? entries,
}) =>
    QueueState.fromJson(_queueStateJson(
      version: version,
      roundId: roundId,
      roundNumber: roundNumber,
      lifecycle: lifecycle,
      policyVersion: policyVersion,
      optOutPolicy: optOutPolicy,
      entries: entries,
    ));

Map<String, dynamic> _queueStateJson({
  required int version,
  String roundId = 'round-1',
  int roundNumber = 1,
  String lifecycle = 'active',
  int policyVersion = 1,
  String optOutPolicy = 'approval_required',
  List<Map<String, dynamic>>? entries,
}) =>
    {
      'session_id': _liveSessionId,
      'round_id': roundId,
      'round_number': roundNumber,
      'round_type': 'revision',
      'lifecycle': lifecycle,
      'surah_id': 2,
      'from_ayah': 1,
      'to_ayah': 5,
      'grading_required': false,
      'selected_entry_id': null,
      'version': version,
      'policy': {
        'population': 'present_at_activation',
        'unfinished_finalization': 'mark_unfinished_skipped',
        'opt_out': optOutPolicy,
        'grade_visibility': 'managers_and_student',
        'grade_correction': 'audited_any_time',
        'version': policyVersion,
      },
      'preorder': const [],
      'entries': entries ??
          [
            {
              'id': 'entry-1',
              'student_id': 'student-1',
              'student_name': 'مريم',
              'position': 1,
              'status': 'waiting',
              'version': 1,
            },
          ],
    };

Map<String, dynamic> _entryJson(
  String id, {
  String studentId = 'student-1',
  String studentName = 'مريم',
  int position = 1,
  String status = 'waiting',
  int version = 1,
  String? grade,
  String? gradeNotes,
  String? optOut,
}) =>
    {
      'id': id,
      'student_id': studentId,
      'student_name': studentName,
      'position': position,
      'status': status,
      if (grade != null) 'grade': grade,
      if (gradeNotes != null) 'grade_notes': gradeNotes,
      if (optOut != null)
        'opt_out_request': {'id': 'request-1', 'status': optOut},
      'version': version,
    };

OptOutResult _optOutResult({
  required String requestStatus,
  required String entryStatus,
}) =>
    OptOutResult.fromJson({
      'request': {
        'id': 'request-1',
        'queue_entry_id': 'entry-1',
        'status': requestStatus,
        'requested_at': '2026-08-30T09:00:00Z',
        'decided_at':
            requestStatus == 'pending' ? null : '2026-08-30T09:01:00Z',
      },
      'entry': _entryJson('entry-1', status: entryStatus, version: 2),
    });

SessionConnection _sessionConnection() => SessionConnection(
      session: _session(),
      mediaConnection: MediaConnection(
        endpoint: 'wss://media.example',
        credential: 'short-lived',
        expiresAt: DateTime.utc(2026, 1, 2),
      ),
    );

SessionModel _session({String status = 'active'}) => SessionModel(
      id: _liveSessionId,
      circleId: 'circle-1',
      status: status,
      mediaMode: 'audio_only',
      participantCount: 0,
      isLocked: false,
    );
