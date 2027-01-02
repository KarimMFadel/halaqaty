import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/identity/identity_provider.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/application/queue_controller.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/data/realtime_session_client.dart';
import 'package:halaqaty_mobile/features/sessions/data/session_api_client.dart';

import '../../../helpers/fake_session_media.dart';
import '../../../helpers/fake_session_room.dart';

/// The live room keeps trying to return by itself (OQ-052).
void main() {
  late FakeMicrophoneMedia media;
  late FakeRoomApi api;
  late FakeRoomRealtime realtime;
  late SessionRoomController room;
  late DateTime now;

  SessionRoomController createRoom({
    double Function()? random,
    FakeLiveRoomService? service,
    QueueController? queue,
    bool Function()? isAppHidden,
  }) =>
      fakeRoomController(
          api: api,
          media: media,
          permission: FakeMicrophonePermission(),
          realtime: realtime,
          random: random,
          service: service,
          queue: queue,
          isAppHidden: isAppHidden,
          now: () => now);

  setUp(() {
    now = DateTime.utc(2026, 12, 31, 10);
    media = FakeMicrophoneMedia();
    api = FakeRoomApi();
    realtime = FakeRoomRealtime();
    room = createRoom();
  });
  tearDown(() => room.dispose());

  /// Lets [seconds] pass, one at a time.
  Future<void> wait(WidgetTester tester, int seconds) async {
    for (var second = 0; second < seconds; second++) {
      now = now.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.pump();
  }

  /// Loses the server: the socket closes and every request fails.
  Future<void> loseServer(WidgetTester tester, {Object? error}) async {
    api.participantsError = error ?? _offline;
    api.joinError = error ?? _offline;
    await realtime.drop();
    await tester.pump();
  }

  void returnServer() {
    api.participantsError = null;
    api.joinError = null;
  }

  /// The media library gave up on its own reconnects.
  Future<void> loseAudio(WidgetTester tester) async {
    media.isConnected = false;
    media.microphoneEnabled.value = false;
    media.connected.value = false;
    await tester.pump();
  }

  /// Waits a while and checks that nothing was tried.
  Future<void> expectNoAttempts(WidgetTester tester) async {
    final before = (api.participantReads, api.joins);
    await wait(tester, 90);
    expect((api.participantReads, api.joins), before);
  }

  void expectWaitingToReturn() {
    expect(room.state.status, SessionRoomStatus.loading);
    expect(room.state.recovery, SessionRoomRecovery.retryable,
        reason: 'Try again stays available');
  }

  group('keeps trying', () {
    testWidgets('and returns without a tap after a long outage',
        (tester) async {
      await room.join(roomSessionId);
      await loseServer(tester);
      await wait(tester, 5 * 60);
      expectWaitingToReturn();

      returnServer();
      await wait(tester, 30);
      expect(room.state.status, SessionRoomStatus.connected);
      expect(room.state.recovery, SessionRoomRecovery.none);
      expect(api.joins, 1, reason: 'the audio never stopped');
    });

    testWidgets('after growing waits that stop growing', (tester) async {
      await room.join(roomSessionId);
      final entered = api.participantReads;
      await loseServer(tester);
      final attempts = <int>[];
      for (var second = 1; second <= 91; second++) {
        final reads = api.participantReads;
        await wait(tester, 1);
        if (api.participantReads > reads) attempts.add(second);
      }
      expect(attempts, [1, 3, 7, 15, 31, 51, 71, 91]);
      expect(api.participantReads, entered + attempts.length);
      room.dispose();
      room = createRoom();
    });

    testWidgets('with a random part, never more than 30 seconds apart',
        (tester) async {
      room.dispose();
      room = createRoom(random: () => 0.999);
      await room.join(roomSessionId);
      final entered = api.participantReads;
      await loseServer(tester);
      await tester.pump(const Duration(milliseconds: 1400));
      expect(api.participantReads, entered);
      await tester.pump(const Duration(milliseconds: 100));
      expect(api.participantReads, entered + 1);

      await wait(tester, 120);
      final reads = api.participantReads;
      await wait(tester, 30);
      expect(api.participantReads, greaterThan(reads));
      room.dispose();
      room = createRoom();
    });

    testWidgets('and offers Try again only once the quick attempts failed',
        (tester) async {
      await room.join(roomSessionId);
      await loseServer(tester);
      expect(room.state.recovery, SessionRoomRecovery.none);
      await wait(tester, 6);
      expect(room.state.recovery, SessionRoomRecovery.none);
      await wait(tester, 1);
      expectWaitingToReturn();
      await room.leave();
    });

    for (final status in [408, 429, 500, 502, 503]) {
      testWidgets('after a passing $status', (tester) async {
        await room.join(roomSessionId);
        await loseServer(tester, error: FakeRoomApi.refusal(status));
        await wait(tester, 60);
        expectWaitingToReturn();
        returnServer();
        await wait(tester, 30);
        expect(room.state.status, SessionRoomStatus.connected);
      });
    }

    testWidgets('when an error only happens to contain 403', (tester) async {
      await room.join(roomSessionId);
      await loseServer(tester,
          error: DioException(
              requestOptions: RequestOptions(),
              type: DioExceptionType.connectionError,
              message: 'Connection refused, port = 54036'));
      await wait(tester, 10);
      expectWaitingToReturn();
      await room.leave();
    });

    testWidgets('when an attempt never gets an answer', (tester) async {
      final gate = Completer<void>();
      await room.join(roomSessionId);
      api.participantsGate = gate;
      await realtime.drop();
      await wait(tester, 2);
      final reads = api.participantReads;
      api.participantsGate = null;
      await wait(tester, 35);
      expect(api.participantReads, greaterThan(reads));
      expect(room.state.status, SessionRoomStatus.connected);

      gate.complete();
      await tester.pump();
      expect(room.state.status, SessionRoomStatus.connected);
    });

    testWidgets('slowly when each connection drops at once, whatever it sent',
        (tester) async {
      await room.join(roomSessionId);
      final entered = api.participantReads;
      for (var second = 0; second < 60; second++) {
        if (room.state.status == SessionRoomStatus.connected) {
          realtime
            ..emit(SessionSnapshotEvent(
                sessionId: roomSessionId,
                participants: const [],
                isLocked: false))
            ..emit(QueueStateEvent(
                sessionId: roomSessionId,
                eventId: 'queue-$second',
                queue: await FakeRecitingQueueApi().getQueue(
                    token: '', sessionId: '', liveSessionId: roomSessionId)));
          await realtime.drop();
        }
        await wait(tester, 1);
      }
      expect(api.participantReads - entered, lessThan(8));
      await room.leave();
    });
  });

  group('waits longer each time', () {
    testWidgets('while only the audio is down, whoever else returns',
        (tester) async {
      await room.join(roomSessionId);
      media.connectError = StateError('no audio');
      await loseAudio(tester);
      final joins = <int>[];
      for (var second = 1; second <= 60; second++) {
        final before = api.joins;
        await wait(tester, 1);
        if (api.joins > before) joins.add(second);
        // The server announces every entry, also a repeated one.
        realtime.emit(ParticipantJoinedEvent(
            sessionId: roomSessionId,
            userId: 'student-$second',
            displayName: 'Student',
            role: CircleRole.student));
      }
      expect(joins, [1, 3, 7, 15, 31, 51]);
      unawaited(room.leave());
      await tester.pump();
    });

    testWidgets('when connections close without ever opening', (tester) async {
      await room.join(roomSessionId);
      final entered = api.participantReads;
      for (var cycle = 0; cycle < 12; cycle++) {
        await wait(tester, 15);
        if (room.state.status == SessionRoomStatus.connected) {
          await realtime.drop();
        }
      }
      expect(api.participantReads - entered, lessThan(9));
      expect(room.state.recovery, SessionRoomRecovery.retryable);
      unawaited(room.leave());
      await tester.pump();
    });

    testWidgets('but starts short again after a steady connection',
        (tester) async {
      await room.join(roomSessionId);
      await loseServer(tester);
      await wait(tester, 60);
      returnServer();
      await wait(tester, 20);
      realtime.emit(SessionSnapshotEvent(
          sessionId: roomSessionId, participants: const [], isLocked: false));
      await wait(tester, 10);
      await realtime.drop();
      await wait(tester, 1);
      expect(room.state.status, SessionRoomStatus.connected);
    });
  });

  group('Try again', () {
    testWidgets('tries at once and drops the waiting attempt', (tester) async {
      await room.join(roomSessionId);
      await loseServer(tester);
      await wait(tester, 8);
      returnServer();

      await room.retry();
      expect(room.state.status, SessionRoomStatus.connected);
      expect(api.joins, 2);
      await expectNoAttempts(tester);
    });

    testWidgets('that fails goes on trying', (tester) async {
      await room.join(roomSessionId);
      await loseServer(tester);
      await wait(tester, 8);

      await room.retry();
      expectWaitingToReturn();
      returnServer();
      await wait(tester, 30);
      expect(room.state.status, SessionRoomStatus.connected);
    });

    testWidgets('whose audio cannot connect goes on trying', (tester) async {
      await room.join(roomSessionId);
      await loseServer(tester);
      await wait(tester, 8);
      returnServer();
      media.connectError = StateError('no audio');

      await room.retry();
      expectWaitingToReturn();
      expect(room.state.isAudioLive, isFalse);
      media.connectError = null;
      await wait(tester, 30);
      expect(room.state.status, SessionRoomStatus.connected);
      expect(room.state.isAudioLive, isTrue);
    });

    testWidgets('that gets no answer goes on trying', (tester) async {
      await room.join(roomSessionId);
      await loseServer(tester);
      await wait(tester, 8);
      returnServer();
      api.joinGate = Completer<void>();
      unawaited(room.retry());
      await wait(tester, 31);
      expectWaitingToReturn();
      api.joinGate = null;
      await wait(tester, 30);
      expect(room.state.status, SessionRoomStatus.connected);
    });

    testWidgets('a first entry that fails waits for a tap', (tester) async {
      api.joinError = _offline;
      await room.join(roomSessionId);
      expect(room.state.status, SessionRoomStatus.error);
      expect(room.state.recovery, SessionRoomRecovery.retryable);
      await expectNoAttempts(tester);
    });
  });

  group('lost audio', () {
    testWidgets('enters again by itself with the microphone off',
        (tester) async {
      await room.join(roomSessionId);
      await room.openMicrophone();
      await loseServer(tester);
      await loseAudio(tester);
      expectWaitingToReturn();
      expect(room.state.isAudioLive, isFalse);
      expect(room.state.isMicrophoneOn, isFalse);

      await wait(tester, 60);
      expectWaitingToReturn();
      returnServer();
      await wait(tester, 30);
      expect(room.state.status, SessionRoomStatus.connected);
      expect(room.state.isAudioLive, isTrue);
      expect(room.state.isMicrophoneOn, isFalse);
      expect(media.microphoneCommands, [true],
          reason: 'only the person opened it');
    });

    testWidgets('takes the notification away until the audio is back',
        (tester) async {
      final service = FakeLiveRoomService();
      room.dispose();
      room = createRoom(service: service);
      await room.join(roomSessionId);
      await room.openMicrophone();
      await loseServer(tester);
      await loseAudio(tester);
      expect(service.shown, isNull);
      await wait(tester, 20);
      expect(service.shown, isNull);

      returnServer();
      await wait(tester, 30);
      expect(service.shownMicrophoneOpen, isFalse);
    });

    testWidgets(
        'while the app is hidden returns once it is on screen, so that no '
        'sound plays without its notification', (tester) async {
      var isHidden = false;
      room.dispose();
      room = createRoom(isAppHidden: () => isHidden);
      await room.join(roomSessionId);
      isHidden = true;
      await loseAudio(tester);
      await expectNoAttempts(tester);
      expectWaitingToReturn();

      isHidden = false;
      room.appShown();
      await tester.pump();
      expect(api.joins, 2);
      expect(room.state.status, SessionRoomStatus.connected);
      room.appShown();
      await tester.pump();
      expect(api.joins, 2);
    });

    testWidgets('a room that closed while the app was hidden does not return',
        (tester) async {
      room.dispose();
      room = createRoom(isAppHidden: () => true);
      await room.join(roomSessionId);
      await loseAudio(tester);
      await expectNoAttempts(tester);

      room.dispose();
      room.appShown();
      await tester.pump();
      expect(api.joins, 1);
      room = createRoom();
    });

    testWidgets('waits for a tap when the person is on another device',
        (tester) async {
      await room.join(roomSessionId);
      media.isOnOtherDevice = true;
      await loseAudio(tester);
      expect(room.state.status, SessionRoomStatus.error);
      expect(room.state.recovery, SessionRoomRecovery.retryable);
      await expectNoAttempts(tester);
    });

    testWidgets('finds that the session ended', (tester) async {
      await room.join(roomSessionId);
      api
        ..joinError = FakeRoomApi.conflict()
        ..listedStatus = 'ended';
      await loseAudio(tester);
      await wait(tester, 2);
      expect(room.state.status, SessionRoomStatus.ended);
      await expectNoAttempts(tester);
    });

    testWidgets('that comes back late from an abandoned attempt is not heard',
        (tester) async {
      await room.join(roomSessionId);
      await loseAudio(tester);
      final gate = media.connectGate = Completer<void>();
      await wait(tester, 32);
      expectWaitingToReturn();
      gate.complete();
      await tester.pump();
      expect(media.isConnected, isFalse);
      unawaited(room.leave());
      await tester.pump();
    });
  });

  testWidgets('a microphone that cannot close cuts the audio and returns',
      (tester) async {
    await room.join(roomSessionId);
    await room.openMicrophone();
    media.microphoneError = StateError('stuck');
    await room.closeMicrophone();
    expect(media.isConnected, isFalse);
    expectWaitingToReturn();
    await wait(tester, 2);
    expect(room.state.status, SessionRoomStatus.connected);
    expect(room.state.isMicrophoneOn, isFalse);
  });

  testWidgets('nothing enters again while the server is told of leaving',
      (tester) async {
    await room.join(roomSessionId);
    await loseAudio(tester);
    api.leaveGate = Completer<void>();
    unawaited(room.othersLeftWithoutManager());
    await wait(tester, 2);
    expect(api.joins, 1);
    api.leaveGate!.complete();
    await tester.pump();
    unawaited(room.leave());
    await tester.pump();
    await expectNoAttempts(tester);
  });

  testWidgets('entering again after leaving is a first entry', (tester) async {
    await room.join(roomSessionId);
    unawaited(room.leave());
    await tester.pump();
    api.joinError = FakeRoomApi.conflict();
    await room.join(roomSessionId);
    expect(room.state.status, SessionRoomStatus.error);
    await expectNoAttempts(tester);
  });

  testWidgets('a failed entry after leaving has no sound behind it',
      (tester) async {
    await room.join(roomSessionId);
    unawaited(room.leave());
    await tester.pump();
    api.participantsError = _offline;
    await room.join(roomSessionId);
    expect(room.state.status, SessionRoomStatus.error);
    expect(media.isConnected, isFalse);
  });

  group('stops when', () {
    testWidgets('the person leaves', (tester) async {
      await room.join(roomSessionId);
      await loseServer(tester);
      await wait(tester, 10);
      await room.leave();
      expect(room.state.status, SessionRoomStatus.idle);
      await expectNoAttempts(tester);
    });

    testWidgets('the room is disposed, as signing out does', (tester) async {
      await room.join(roomSessionId);
      await loseServer(tester);
      await wait(tester, 10);
      room.dispose();
      await expectNoAttempts(tester);
      room = createRoom();
    });

    testWidgets('a teacher removes the person', (tester) async {
      await room.join(roomSessionId);
      await loseServer(tester);
      await wait(tester, 10);
      await media.remove();
      expect(room.state.isRemoved, isTrue);
      expect(room.state.recovery, SessionRoomRecovery.terminal);
      await expectNoAttempts(tester);
    });

    testWidgets('the session ended meanwhile, although nobody said so',
        (tester) async {
      api.participantsList = const [_me];
      await room.join(roomSessionId);
      await loseServer(tester);
      await wait(tester, 10);
      returnServer();
      api
        ..participantsList = const [_meAway]
        ..listedStatus = 'ended';
      await wait(tester, 30);
      expect(room.state.status, SessionRoomStatus.ended);
      expect(room.state.isAudioLive, isFalse);
      await expectNoAttempts(tester);
    });

    for (final status in [401, 403, 404]) {
      testWidgets('the server refuses for good with $status', (tester) async {
        await room.join(roomSessionId);
        await loseServer(tester, error: FakeRoomApi.refusal(status));
        await wait(tester, 2);
        expect(room.state.status, SessionRoomStatus.error);
        expect(room.state.recovery, SessionRoomRecovery.terminal);
        expect(media.isConnected, isFalse);
        await expectNoAttempts(tester);
      });
    }

    for (final error in [
      const SignedOutException(),
      IdentityFailure(IdentityFailureKind.disabled),
    ]) {
      testWidgets('the sign-in is over: ${error.runtimeType}', (tester) async {
        await room.join(roomSessionId);
        await loseServer(tester, error: error);
        await wait(tester, 2);
        expect(room.state.recovery, SessionRoomRecovery.terminal);
        await expectNoAttempts(tester);
      });
    }
  });

  testWidgets(
      'someone the server does not count as present yet is not shown as '
      'back, because it would send them no events', (tester) async {
    api.participantsList = const [_me];
    await room.join(roomSessionId);
    await room.openMicrophone();
    api.participantsList = const [_meAway];
    await realtime.drop();
    await wait(tester, 10);
    expectWaitingToReturn();
    expect(room.state.isMicrophoneOn, isTrue, reason: 'XF-005');

    api.participantsList = const [_me];
    await wait(tester, 30);
    expect(room.state.status, SessionRoomStatus.connected);
    expect(room.state.isMicrophoneOn, isTrue);
    expect(api.joins, 1);
  });

  testWidgets('returning shows the current turn and people', (tester) async {
    final queueApi = FakeRecitingQueueApi()..entryStatus = 'waiting';
    final queue = QueueController(
        queueApi, () async => (token: 'token', sessionId: 'backend-session'),
        realtime: realtime);
    room.dispose();
    room = createRoom(queue: queue);
    api.participantsList = const [_me];
    await room.join(roomSessionId);
    await loseServer(tester);
    await wait(tester, 20);

    queueApi.entryStatus = 'reciting';
    api.participantsList = const [_me, _teacher];
    returnServer();
    await wait(tester, 30);
    expect(room.state.status, SessionRoomStatus.connected);
    expect(room.state.queueState?.queue?.selectedEntryId, 'entry-1');
    expect(room.state.participants, hasLength(2));
    room.dispose();
    queue.dispose();
    room = createRoom();
  });
}

final _offline = DioException(
    requestOptions: RequestOptions(), type: DioExceptionType.connectionError);

const _me = SessionParticipant(
    userId: 'me',
    displayName: 'Sara',
    role: CircleRole.student,
    isCurrentlyPresent: true);
const _meAway = SessionParticipant(
    userId: 'me',
    displayName: 'Sara',
    role: CircleRole.student,
    isCurrentlyPresent: false);
const _teacher = SessionParticipant(
    userId: 'teacher',
    displayName: 'Maryam',
    role: CircleRole.teacher,
    isCurrentlyPresent: true);
