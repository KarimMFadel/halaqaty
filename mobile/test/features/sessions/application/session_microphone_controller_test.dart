import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/application/microphone_permission.dart';
import 'package:halaqaty_mobile/features/sessions/application/queue_controller.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/data/realtime_session_client.dart';
import 'package:halaqaty_mobile/features/sessions/data/session_api_client.dart';

import '../../../helpers/fake_session_media.dart';
import '../../../helpers/fake_session_room.dart';

void main() {
  late FakeMicrophoneMedia media;
  late FakeMicrophonePermission permission;
  late FakeRoomApi api;
  late FakeRoomRealtime realtime;
  late SessionRoomController room;

  setUp(() {
    media = FakeMicrophoneMedia();
    permission = FakeMicrophonePermission();
    api = FakeRoomApi();
    realtime = FakeRoomRealtime();
    room = fakeRoomController(
        api: api, media: media, permission: permission, realtime: realtime);
  });
  tearDown(() => room.dispose());

  Future<void> joinWithMicrophoneOn() async {
    await room.join(roomSessionId);
    await room.openMicrophone();
    expect(room.state.isMicrophoneOn, isTrue);
  }

  group('opening', () {
    test('entering asks for nothing and opens nothing', () async {
      await room.join(roomSessionId);

      expect(room.state.isAudioLive, isTrue);
      expect(room.state.isMicrophoneOn, isFalse);
      expect(media.microphoneCommands, isEmpty);
      expect(permission.requests, 0);
    });

    test('is pending until the microphone is really on', () async {
      await room.join(roomSessionId);
      media.microphoneGate = Completer<void>();

      final opening = room.openMicrophone();
      await pumpEventQueue();
      expect(room.state.isMicrophonePending, isTrue);
      expect(room.state.isMicrophoneOn, isFalse);
      // A second tap while pending does nothing.
      await room.openMicrophone();

      media.microphoneGate!.complete();
      await opening;
      expect(room.state.isMicrophonePending, isFalse);
      expect(room.state.isMicrophoneOn, isTrue);
      expect(media.microphoneCommands, [true]);
    });

    test('a failure shows off with a reason and can be tried again', () async {
      await room.join(roomSessionId);
      media.microphoneError = StateError('device busy');

      await room.openMicrophone();
      expect(room.state.isMicrophoneOn, isFalse);
      expect(room.state.isMicrophonePending, isFalse);
      expect(room.state.microphoneNotice, MicrophoneNotice.openFailed);
      expect(room.state.status, SessionRoomStatus.connected);

      media.microphoneError = null;
      await room.openMicrophone();
      expect(room.state.isMicrophoneOn, isTrue);
      expect(room.state.microphoneNotice, isNull);
    });

    for (final (access, notice) in [
      (MicrophoneAccess.denied, MicrophoneNotice.permissionDenied),
      (
        MicrophoneAccess.permanentlyDenied,
        MicrophoneNotice.permissionPermanentlyDenied
      ),
    ]) {
      test('${access.name} permission keeps the person listening', () async {
        await room.join(roomSessionId);
        permission.access = access;

        await room.openMicrophone();

        expect(room.state.microphoneNotice, notice);
        expect(room.state.isAudioLive, isTrue);
        expect(media.microphoneCommands, isEmpty);
      });
    }

    test('leaving during the system prompt never opens the microphone',
        () async {
      await room.join(roomSessionId);
      permission.promptGate = Completer<void>();
      final opening = room.openMicrophone();

      await room.leave();
      permission.promptGate!.complete();
      await opening;

      expect(media.microphoneCommands, isEmpty);
      expect(room.state.isMicrophoneOn, isFalse);
    });

    test('coming back waits for the latest departure', () async {
      await room.join(roomSessionId);
      api.leaveGate = Completer<void>();
      await room.leave();

      final rejoining = room.join(roomSessionId);
      await pumpEventQueue();
      expect(media.connections, 1);

      // Leaving again while the first departure is still on its way.
      final firstGate = api.leaveGate!;
      final secondGate = api.leaveGate = Completer<void>();
      await room.leave();
      firstGate.complete();
      await rejoining;
      final again = room.join(roomSessionId);
      await pumpEventQueue();
      expect(media.connections, 1);
      secondGate.complete();
      await again;
      expect(media.connections, 2);
    });

    test('closing during the system prompt never opens the microphone',
        () async {
      await room.join(roomSessionId);
      permission.promptGate = Completer<void>();
      final opening = room.openMicrophone();

      await room.closeMicrophone();
      permission.promptGate!.complete();
      await opening;

      expect(media.microphoneCommands, isNot(contains(true)));
      expect(room.state.isMicrophoneOn, isFalse);
      expect(room.state.isMicrophonePending, isFalse);
    });
  });

  group('turning off', () {
    test('a manager mute shows off with a notice and can be reopened',
        () async {
      await joinWithMicrophoneOn();

      media.microphoneEnabled.value = false;
      expect(room.state.isMicrophoneOn, isFalse);
      expect(room.state.microphoneNotice, MicrophoneNotice.muted);

      await room.openMicrophone();
      expect(room.state.isMicrophoneOn, isTrue);
    });

    test('closing it yourself gives no notice', () async {
      await joinWithMicrophoneOn();

      await room.closeMicrophone();

      expect(room.state.isMicrophoneOn, isFalse);
      expect(room.state.microphoneNotice, isNull);
      expect(room.state.isAudioLive, isTrue);
    });

    test('a microphone that cannot be closed disconnects the audio', () async {
      await joinWithMicrophoneOn();
      media.microphoneError = StateError('stuck');

      await room.closeMicrophone();

      expect(media.isConnected, isFalse);
      expect(room.state.isAudioLive, isFalse);
      expect(room.state.status, SessionRoomStatus.error);
      expect(room.state.recovery, SessionRoomRecovery.retryable);
    });

    testWidgets(
        'a dropped realtime socket keeps audio and the microphone, which can '
        'close but not open until it is back (FR-019)', (tester) async {
      await joinWithMicrophoneOn();

      await realtime.drop(offline: true);
      await tester.pump();
      expect(room.state.status, SessionRoomStatus.loading);
      expect(room.state.isAudioLive, isTrue);
      expect(room.state.isMicrophoneOn, isTrue, reason: 'XF-005');

      await outlastRealtimeRetries(tester);
      expect(room.state.status, SessionRoomStatus.error);
      expect(room.state.isMicrophoneOn, isTrue);
      await room.closeMicrophone();
      expect(media.microphoneEnabled.value, isFalse);
      await room.openMicrophone();
      expect(media.microphoneEnabled.value, isFalse);
    });

    testWidgets(
        'the realtime connection comes back by itself with fresh credentials, '
        'and the microphone stays as it was (OQ-052, XF-005)', (tester) async {
      await joinWithMicrophoneOn();
      final joins = api.joins;
      final participantReads = api.participantReads;

      await realtime.drop();
      await tester.pump();
      expect(room.state.status, SessionRoomStatus.loading);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();

      expect(room.state.status, SessionRoomStatus.connected);
      expect(room.state.isMicrophoneOn, isTrue);
      expect(api.joins, joins, reason: 'media stays; only realtime returns');
      expect(api.participantReads, participantReads + 1,
          reason: 'what changed meanwhile is read again');
      expect(media.microphoneCommands, [true]);
    });

    testWidgets('a drop after the connection came back gets all its retries',
        (tester) async {
      await room.join(roomSessionId);
      for (var drop = 0; drop < 4; drop++) {
        await realtime.drop();
        await tester.pump();
        // An event proves the connection worked.
        await tester.pump(const Duration(seconds: 4));
        realtime.emit(speakRequest('event-$drop'));
        room.dismissSpeakRequest();
      }
      expect(room.state.status, SessionRoomStatus.connected);
    });

    testWidgets(
        'a long-lived connection whose reconnects keep failing ends in '
        'Try again, not endless retries (OQ-052)', (tester) async {
      var now = DateTime.utc(2026, 12, 22, 10);
      room.dispose();
      room = fakeRoomController(
          api: api,
          media: media,
          permission: permission,
          realtime: realtime,
          now: () => now);
      await room.join(roomSessionId);
      now = now.add(const Duration(minutes: 5));
      api.participantsError = DioException(
          requestOptions: RequestOptions(path: '/participants'),
          type: DioExceptionType.connectionError);

      await realtime.drop();
      await tester.pump();
      for (var i = 0;
          i < 6 && room.state.status != SessionRoomStatus.error;
          i++) {
        now = now.add(const Duration(seconds: 30));
        await tester.pump(const Duration(seconds: 4));
      }

      expect(room.state.status, SessionRoomStatus.error);
      expect(room.state.recovery, SessionRoomRecovery.retryable);
    });

    testWidgets(
        'a socket that drops right after its snapshot still runs out '
        'of retries', (tester) async {
      await room.join(roomSessionId);
      for (var drop = 0; drop < 4; drop++) {
        await realtime.drop();
        await tester.pump();
        await tester.pump(const Duration(seconds: 4));
        if (room.state.status != SessionRoomStatus.connected) break;
        realtime.emit(SessionSnapshotEvent(
            sessionId: roomSessionId, participants: const [], isLocked: false));
      }
      expect(room.state.status, SessionRoomStatus.error);
    });

    test('audio lost for good shows a failure that Retry can fix', () async {
      await joinWithMicrophoneOn();

      media.microphoneEnabled.value = false;
      media.connected.value = false;
      await pumpEventQueue();

      expect(room.state.status, SessionRoomStatus.error);
      expect(room.state.recovery, SessionRoomRecovery.retryable);
      expect(room.state.isAudioLive, isFalse);
      expect(room.state.microphoneNotice, isNull);

      await room.retry();
      expect(room.state.status, SessionRoomStatus.connected);
      expect(room.state.isAudioLive, isTrue);
      expect(room.state.isMicrophoneOn, isFalse);
    });

    // T116 (G-07): while connected, the media server keeps the provider's
    // credential fresh; once audio is lost, the app must never come back
    // with the credential it had, which may have expired.
    test('after a short credential runs out, Retry connects with a new one',
        () async {
      final now = DateTime.now().toUtc();
      api.mediaConnections.addAll([
        MediaConnection(
            endpoint: 'wss://media.example',
            credential: 'short-lived',
            expiresAt: now.add(const Duration(milliseconds: 50))),
        MediaConnection(
            endpoint: 'wss://media.example',
            credential: 'fresh',
            expiresAt: now.add(const Duration(hours: 1))),
      ]);
      await room.join(roomSessionId);
      await Future<void>.delayed(const Duration(milliseconds: 100));

      media.connected.value = false;
      await pumpEventQueue();
      expect(room.state.recovery, SessionRoomRecovery.retryable);

      await room.retry();
      expect(room.state.status, SessionRoomStatus.connected);
      expect(media.credentials, ['short-lived', 'fresh']);
      expect(api.joins, 2, reason: 'each connect asks the server again');
      expect(room.state.connection?.mediaConnection.credential, 'fresh');
    });

    test('Retry closes the microphone before it reconnects', () async {
      await joinWithMicrophoneOn();
      await realtime.drop();
      await pumpEventQueue();
      final joinGate = api.joinGate = Completer<void>();

      final retrying = room.retry();
      await pumpEventQueue();
      expect(media.microphoneEnabled.value, isFalse);
      expect(media.isConnected, isTrue, reason: 'still listening');

      joinGate.complete();
      await retrying;
      expect(room.state.status, SessionRoomStatus.connected);
      expect(room.state.isMicrophoneOn, isFalse);
    });

    test('a Retry refused for good disconnects the earlier audio', () async {
      await joinWithMicrophoneOn();
      await realtime.drop();
      await pumpEventQueue();
      api.joinError = StateError('403 session ended');

      await room.retry();

      expect(room.state.recovery, SessionRoomRecovery.terminal);
      expect(media.isConnected, isFalse);
      expect(room.state.isAudioLive, isFalse);
    });

    test('leaving and rejoining starts with it off', () async {
      await joinWithMicrophoneOn();

      await room.leave();
      expect(media.isConnected, isFalse);
      expect(room.state.isMicrophoneOn, isFalse);
      await room.join(roomSessionId);

      expect(room.state.isMicrophoneOn, isFalse);
      expect(media.microphoneCommands, [true]);
    });

    test('leaving while still connecting does not leave audio connected',
        () async {
      final gate = media.connectGate = Completer<void>();
      final joining = room.join(roomSessionId);
      await pumpEventQueue();
      expect(media.connections, 1);

      await room.leave();
      gate.complete();
      await joining;

      expect(media.isConnected, isFalse);
      expect(room.state.status, SessionRoomStatus.idle);
      expect(room.state.isAudioLive, isFalse);
    });

    test('a session.ended event disconnects media', () async {
      await joinWithMicrophoneOn();

      realtime.emit(const SessionEndedEvent(sessionId: roomSessionId));
      await pumpEventQueue();

      expect(media.isConnected, isFalse);
      expect(room.state.status, SessionRoomStatus.ended);
      expect(room.state.isMicrophoneOn, isFalse);
    });

    test('ending the session yourself disconnects media', () async {
      room.dispose();
      room = fakeRoomController(
          api: api,
          media: media,
          permission: permission,
          realtime: realtime = FakeRoomRealtime(),
          isModerator: true);
      await joinWithMicrophoneOn();

      await room.endSession();

      expect(media.isConnected, isFalse);
      expect(room.state.status, SessionRoomStatus.ended);
    });
  });

  group('request to speak, participant', () {
    test('shows the request without opening the microphone', () async {
      await room.join(roomSessionId);

      realtime.emit(speakRequest('event-1', role: CircleRole.supervisor));

      expect(room.state.speakRequest?.requestedByRole, CircleRole.supervisor);
      expect(media.microphoneCommands, isEmpty);
    });

    test('opening the microphone answers it', () async {
      await room.join(roomSessionId);
      realtime.emit(speakRequest('event-1'));

      await room.openMicrophone();

      expect(room.state.speakRequest, isNull);
    });

    test('a redelivered event does not come back after it is dismissed',
        () async {
      await room.join(roomSessionId);
      realtime.emit(speakRequest('event-1'));
      room.dismissSpeakRequest();

      realtime.emit(speakRequest('event-1'));
      expect(room.state.speakRequest, isNull);

      realtime.emit(speakRequest('event-2'));
      expect(room.state.speakRequest?.eventId, 'event-2');
    });

    testWidgets('closes 20 seconds after it arrives', (tester) async {
      await room.join(roomSessionId);
      realtime.emit(speakRequest('event-1'));

      await tester.pump(const Duration(seconds: 19));
      expect(room.state.speakRequest, isNotNull);
      await tester.pump(const Duration(seconds: 1));
      expect(room.state.speakRequest, isNull);
    });

    test('closes when Retry starts, because it cannot be answered', () async {
      await room.join(roomSessionId);
      realtime.emit(speakRequest('event-1'));
      await pumpEventQueue();
      expect(room.state.speakRequest, isNotNull);
      media.connectGate = Completer<void>();

      final retrying = room.retry();
      expect(room.state.speakRequest, isNull);

      media.connectGate!.complete();
      await retrying;
    });

    test('closes when the session ends', () async {
      await room.join(roomSessionId);
      realtime.emit(speakRequest('event-1'));

      realtime.emit(const SessionEndedEvent(sessionId: roomSessionId));

      expect(room.state.speakRequest, isNull);
    });
  });

  group('F-020 T007a: the role follows the server', () {
    const me = SessionParticipant(
        userId: 'me',
        displayName: 'Sara',
        role: CircleRole.teacher,
        isCurrentlyPresent: true);
    const meAsStudent = SessionParticipant(
        userId: 'me',
        displayName: 'Sara',
        role: CircleRole.student,
        isCurrentlyPresent: true);

    testWidgets('Try again takes the role the server gives now',
        (tester) async {
      api.joinsAsModerator = true;
      await room.join(roomSessionId);
      expect(room.state.isModerator, isTrue);

      api.joinsAsModerator = false;
      await realtime.drop(offline: true);
      await outlastRealtimeRetries(tester);
      realtime.offline = false;
      await room.retry();
      expect(room.state.isModerator, isFalse);
    });

    testWidgets('an automatic reconnect reads the role from who is present',
        (tester) async {
      api
        ..joinsAsModerator = true
        ..participantsList = const [me];
      await room.join(roomSessionId);

      api.participantsList = const [meAsStudent];
      await realtime.drop();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(room.state.status, SessionRoomStatus.connected);
      expect(room.state.isModerator, isFalse);
    });

    testWidgets('a refused action reads the role again', (tester) async {
      api
        ..joinsAsModerator = true
        ..participantsList = const [me];
      await room.join(roomSessionId);

      api
        ..participantsList = const [meAsStudent]
        ..lockError = FakeRoomApi.forbidden();
      await room.setLock(true);
      expect(room.state.actionErrorMessage, isNotNull);
      expect(room.state.isModerator, isFalse);
    });

    testWidgets('another failure keeps the role', (tester) async {
      api
        ..joinsAsModerator = true
        ..participantsList = const [meAsStudent]
        ..lockError = FakeRoomApi.conflict();
      await room.join(roomSessionId);
      await room.setLock(true);
      expect(room.state.isModerator, isTrue);
    });
  });

  group('the queue does not change while someone else recites', () {
    for (final (name, isAsked, respond) in [
      (
        'opening the microphone unasked',
        false,
        (WidgetTester _, SessionRoomController room) => room.openMicrophone()
      ),
      (
        'opening it for a request',
        true,
        (WidgetTester _, SessionRoomController room) => room.openMicrophone()
      ),
      (
        'dismissing the request',
        true,
        (WidgetTester _, SessionRoomController room) async =>
            room.dismissSpeakRequest()
      ),
      (
        'ignoring the request',
        true,
        (WidgetTester tester, SessionRoomController _) =>
            tester.pump(const Duration(seconds: 20))
      ),
    ]) {
      testWidgets('after $name', (tester) async {
        final commands = <String>[];
        final dio = Dio()
          ..interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
            commands.add('${options.method} ${options.path}');
            handler.reject(DioException(requestOptions: options));
          }));
        final queue = QueueController(FakeRecitingQueueApi(dio),
            () async => (token: 'token', sessionId: 'backend-session'),
            realtime: realtime);
        addTearDown(queue.dispose);
        final student = fakeRoomController(
            api: api,
            media: media,
            permission: permission,
            realtime: realtime,
            queue: queue);
        addTearDown(student.dispose);
        await student.join(roomSessionId);
        final before = queue.state.queue;
        expect(before?.entries.single.status, 'reciting');
        if (isAsked) realtime.emit(speakRequest('event-1'));
        expect(student.state.speakRequest, isAsked ? isNotNull : isNull);

        await respond(tester, student);

        expect(student.state.speakRequest, isNull);
        expect(queue.state.queue, same(before));
        expect(student.state.queueState?.queue, same(before));
        expect(commands, isEmpty);
      });
    }
  });

  group('request to speak, manager', () {
    setUp(() {
      room.dispose();
      room = fakeRoomController(
          api: api,
          media: media,
          permission: permission,
          realtime: realtime = FakeRoomRealtime(),
          isModerator: true);
    });

    testWidgets('is shown as sent for 15 seconds', (tester) async {
      await room.join(roomSessionId);

      await room.askToSpeak('student-1');
      expect(api.speakRequests, ['student-1']);
      expect(room.state.askedToSpeakUserIds, {'student-1'});

      await tester.pump(const Duration(seconds: 14));
      expect(room.state.askedToSpeakUserIds, {'student-1'});
      await tester.pump(const Duration(seconds: 1));
      expect(room.state.askedToSpeakUserIds, isEmpty);
    });

    test('is also shown as sent when someone asked moments ago', () async {
      await room.join(roomSessionId);
      api.speakRequestStatus = 429;

      await room.askToSpeak('student-1');

      expect(room.state.askedToSpeakUserIds, {'student-1'});
      expect(room.state.actionErrorMessage, isNull);
    });

    test('is not shown as sent when it failed', () async {
      await room.join(roomSessionId);
      api.speakRequestStatus = 404;

      await room.askToSpeak('student-1');

      expect(room.state.askedToSpeakUserIds, isEmpty);
      expect(room.state.actionErrorMessage, isNotNull);
    });
  });

  test('a student cannot ask anyone to speak', () async {
    await room.join(roomSessionId);

    await room.askToSpeak('student-2');

    expect(api.speakRequests, isEmpty);
  });

  test('the request calls the contract route', () async {
    final dio = Dio(BaseOptions(baseUrl: 'http://api.test'));
    RequestOptions? sent;
    dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      sent = options;
      handler.resolve(Response(requestOptions: options, statusCode: 204));
    }));

    await SessionApiClient(dio).requestToSpeak(
        token: 'token',
        sessionId: 'backend-session',
        liveSessionId: 'live-1',
        userId: 'student-1');

    expect(sent?.method, 'POST');
    expect(sent?.path, '/sessions/live-1/participants/student-1/speak-request');
    expect(sent?.data, isNull);
  });
}
