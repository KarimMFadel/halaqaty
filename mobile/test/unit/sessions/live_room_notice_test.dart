import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/audio/live_room_service.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/application/live_room_notice.dart';
import 'package:halaqaty_mobile/features/sessions/application/queue_controller.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/data/queue_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/data/realtime_session_client.dart';
import 'package:halaqaty_mobile/features/sessions/domain/session_models.dart';

const _me = 'me';

final _connection = SessionConnection(
  session: const SessionModel(
      id: 'session-1',
      circleId: 'circle-1',
      status: 'active',
      mediaMode: 'audio',
      participantCount: 1,
      isLocked: false),
  mediaConnection: MediaConnection(
      endpoint: 'wss://media', credential: 'x', expiresAt: DateTime(2030)),
);

void main() {
  LiveRoomStanding? standing(SessionRoomState room) => liveRoomNotice(room,
          sessionId: 'session-1', microphoneOpen: room.isMicrophoneOn)
      ?.standing;
  LiveRoomCommand? button(SessionRoomState room) => liveRoomNotice(room,
          sessionId: 'session-1', microphoneOpen: room.isMicrophoneOn)
      ?.button;

  group('the first state that applies is said', () {
    // Every later reason holds at once, so only the order decides.
    final asked = _room(
      queue: _queue('reciting'),
      notice: MicrophoneNotice.muted,
      request: _request(CircleRole.teacher),
    );
    for (final (name, room, expected) in [
      (
        'reconnecting',
        asked.copyWith(status: SessionRoomStatus.loading),
        LiveRoomStanding.reconnecting
      ),
      (
        'reconnecting failed',
        asked.copyWith(status: SessionRoomStatus.error),
        LiveRoomStanding.disconnected
      ),
      ('asked by a teacher', asked, LiveRoomStanding.askedByTeacher),
      (
        'asked by a supervisor',
        asked.copyWith(speakRequest: _request(CircleRole.supervisor)),
        LiveRoomStanding.askedBySupervisor
      ),
      (
        'asked by an unknown role',
        asked.copyWith(speakRequest: _request(CircleRole.unknown)),
        LiveRoomStanding.asked
      ),
      (
        'reciting',
        asked.copyWith(clearSpeakRequest: true),
        LiveRoomStanding.reciting
      ),
      (
        'chosen, though muted earlier',
        _room(
            queue: _queue('waiting', chosen: 'mine'),
            notice: MicrophoneNotice.muted),
        LiveRoomStanding.chosen
      ),
      (
        'next, though muted earlier',
        _room(queue: _queue('waiting'), notice: MicrophoneNotice.muted),
        LiveRoomStanding.next
      ),
      (
        'next after another student is chosen',
        _room(queue: _queue('waiting', chosen: 'other', before: true)),
        LiveRoomStanding.next
      ),
      (
        'muted while others wait first',
        _room(
            queue: _queue('waiting', before: true),
            notice: MicrophoneNotice.muted),
        LiveRoomStanding.muted
      ),
      (
        'a call took the audio',
        _room(notice: MicrophoneNotice.interrupted),
        LiveRoomStanding.audioTaken
      ),
      (
        'a refused press',
        _room(notice: MicrophoneNotice.refusedAudioInUse),
        LiveRoomStanding.listening
      ),
      (
        'a round that has not started',
        _room(queue: _queue('waiting', lifecycle: 'prepared')),
        LiveRoomStanding.listening
      ),
      (
        'a finished turn',
        _room(queue: _queue('completed')),
        LiveRoomStanding.listening
      ),
      ('no round', _room(), LiveRoomStanding.listening),
    ]) {
      test(name, () => expect(standing(room), expected));
    }
  });

  test('the first entry does not say reconnecting', () {
    const entering =
        SessionRoomState(status: SessionRoomStatus.loading, isAudioLive: true);
    expect(standing(entering), LiveRoomStanding.listening);
    expect(button(entering), isNull);
  });

  for (final status in ['waiting', 'reciting']) {
    test('a teacher sees no turn state ($status)', () {
      expect(standing(_room(queue: _queue(status), isModerator: true)),
          LiveRoomStanding.listening);
    });
  }

  for (final status in [SessionRoomStatus.idle, SessionRoomStatus.ended]) {
    test('nothing is said once the room is ${status.name}', () {
      expect(standing(_room().copyWith(status: status)), isNull);
    });
  }

  group('the one button', () {
    for (final (name, room, expected) in [
      ('open, also when it is not the turn', _room(), LiveRoomCommand.open),
      (
        'close, also without a connection',
        _room().copyWith(status: SessionRoomStatus.error, isMicrophoneOn: true),
        LiveRoomCommand.close
      ),
      (
        'none without a connection',
        _room().copyWith(status: SessionRoomStatus.loading),
        null
      ),
      (
        'none during a voice message',
        _room().copyWith(isVoiceBusy: true),
        null
      ),
    ]) {
      test(name, () => expect(button(room), expected));
    }
  });

  test('a voice message is said apart from the state', () {
    final notice = liveRoomNotice(
        _room(queue: _queue('reciting')).copyWith(isVoiceBusy: true),
        sessionId: 'session-1',
        microphoneOpen: false)!;
    expect(notice.standing, LiveRoomStanding.reciting);
    expect(notice.voiceMessage, isTrue);
  });
}

SessionRoomState _room({
  QueueState? queue,
  MicrophoneNotice? notice,
  SpeakRequestedEvent? request,
  bool isModerator = false,
}) =>
    SessionRoomState(
      status: SessionRoomStatus.connected,
      connection: _connection,
      isAudioLive: true,
      isModerator: isModerator,
      currentUserId: _me,
      queueState: QueueControllerState(queue: queue),
      microphoneNotice: notice,
      speakRequest: request,
    );

SpeakRequestedEvent _request(CircleRole role) => SpeakRequestedEvent(
    sessionId: 'session-1', eventId: 'ask-1', requestedByRole: role);

/// My own entry with [status], with another waiting student [before] me or
/// after me.
QueueState _queue(String status,
    {String? chosen, bool before = false, String lifecycle = 'active'}) {
  Map<String, Object> entry(String id, String student, int position, String s) {
    return {
      'id': id,
      'student_id': student,
      'student_name': 'Student',
      'position': position,
      'status': s,
      'version': 1,
    };
  }

  return QueueState.fromJson({
    'session_id': 'session-1',
    'round_id': 'round-1',
    'round_number': 1,
    'round_type': 'revision',
    'lifecycle': lifecycle,
    'surah_id': 2,
    'from_ayah': 1,
    'to_ayah': 5,
    'grading_required': false,
    'selected_entry_id': chosen,
    'version': 1,
    'policy': const {
      'population': 'present_at_activation',
      'unfinished_finalization': 'mark_unfinished_skipped',
      'opt_out': 'approval_required',
      'grade_visibility': 'managers_and_student',
      'grade_correction': 'audited_any_time',
      'version': 1,
    },
    'preorder': const <Object>[],
    'entries': [
      entry('other', 'other', before ? 1 : 3, 'waiting'),
      entry('mine', _me, 2, status),
    ],
  });
}
