import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/data/livekit_media_session.dart';
import 'package:halaqaty_mobile/features/sessions/data/realtime_session_client.dart';
import 'package:halaqaty_mobile/features/sessions/data/session_api_client.dart';
import 'package:integration_test/integration_test.dart';

import 'helpers/real_live_session.dart';

/// Connects the app's LiveKit adapter to a real LiveKit server. Fakes agreed
/// with two mistakes that the phones of 2026-12-21 showed: the first join
/// failed, and closing your own microphone said someone had muted you.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a student joins, speaks, is muted, leaves, and comes back',
      (_) async {
    if (Platform.isAndroid) {
      markTestSkipped('Android asks for the microphone; run this on Linux.');
      return;
    }
    final session = await RealLiveSession.create(
        'MEDIA', ['STUDENT'], Platform.environment);
    if (session == null) {
      markTestSkipped('MEDIA_* accounts are missing; see the runbook.');
      return;
    }
    final sessions = SessionApiClient(session.dio);
    final (:token, :sessionId) = session.teacher.credentials;
    await sessions.start(
        token: token, sessionId: sessionId, liveSessionId: session.id);

    final media = LiveKitMediaSession();
    final realtime = WebSocketRealtimeSessionClient(session.dio);
    addTearDown(realtime.dispose);
    final student = session.students.single;
    final room = SessionRoomController(
        sessions, () async => student.credentials, media,
        realtime: realtime);
    addTearDown(room.dispose);
    addTearDown(media.disconnect);
    final notices = <MicrophoneNotice>[];
    addTearDown(room.addListener((state) {
      if (state.microphoneNotice case final notice?) notices.add(notice);
    }));

    // The first join, on a room that never connected before.
    await room.join(session.id);
    expect(room.state.errorMessage, isNull);
    expect(room.state.status, SessionRoomStatus.connected);
    expect(media.connected.value, isTrue);
    expect(room.state.isMicrophoneOn, isFalse);

    // Their own switch, both ways, never looks like someone else's mute.
    await room.openMicrophone();
    expect(room.state.isMicrophoneOn, isTrue);
    await room.closeMicrophone();
    await _settle();
    expect(room.state.isMicrophoneOn, isFalse);
    expect(notices, isEmpty);

    // The teacher's mute goes through the server and LiveKit.
    await room.openMicrophone();
    expect(room.state.isMicrophoneOn, isTrue);
    await sessions.muteParticipant(
        token: token,
        sessionId: sessionId,
        liveSessionId: session.id,
        userId: student.userId);
    await _waitFor(() => !room.state.isMicrophoneOn);
    expect(notices.toSet(), {MicrophoneNotice.muted});

    await room.openMicrophone();
    expect(room.state.isMicrophoneOn, isTrue);
    await room.leave();
    expect(media.connected.value, isFalse);
    expect(media.microphoneEnabled.value, isFalse);

    await room.join(session.id);
    expect(room.state.status, SessionRoomStatus.connected);
    expect(media.connected.value, isTrue);
    expect(room.state.isMicrophoneOn, isFalse);
  });
}

/// LiveKit's own events arrive a moment after the command that caused them.
Future<void> _settle() => Future<void>.delayed(const Duration(seconds: 2));

Future<void> _waitFor(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 10));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      throw TimeoutException('LiveKit did not report the change');
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
}
