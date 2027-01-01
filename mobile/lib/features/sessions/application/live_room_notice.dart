import 'package:halaqaty_mobile/core/audio/live_room_service.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/application/student_turn.dart';

/// What the lasting notification says about [room] (F-020 FR-017a), or null
/// when the person is in no session. [microphoneOpen] is given apart, because
/// the notification says it just before the microphone opens.
LiveRoomNotice? liveRoomNotice(
  SessionRoomState room, {
  required String sessionId,
  required bool microphoneOpen,
}) {
  if (room.status case SessionRoomStatus.idle || SessionRoomStatus.ended) {
    return null;
  }
  final canOpen = room.status == SessionRoomStatus.connected &&
      room.isAudioLive &&
      !room.isVoiceBusy;
  return LiveRoomNotice(
    sessionId: sessionId,
    standing: _standing(room),
    microphoneOpen: microphoneOpen,
    voiceMessage: room.isVoiceBusy,
    button: microphoneOpen
        ? LiveRoomCommand.close
        : (canOpen ? LiveRoomCommand.open : null),
  );
}

/// The first that applies. Asking to speak comes before the turn, and the turn
/// before a mute, so that a muted student still learns that they are next.
LiveRoomStanding _standing(SessionRoomState room) {
  switch (room.status) {
    // Without a connection yet, the person is only entering.
    case SessionRoomStatus.loading when room.connection != null:
      return LiveRoomStanding.reconnecting;
    case SessionRoomStatus.error:
      return LiveRoomStanding.disconnected;
    default:
  }
  if (room.speakRequest case final request?) {
    return switch (request.requestedByRole) {
      CircleRole.teacher => LiveRoomStanding.askedByTeacher,
      CircleRole.supervisor => LiveRoomStanding.askedBySupervisor,
      CircleRole.student || CircleRole.unknown => LiveRoomStanding.asked,
    };
  }
  if (!room.isModerator) {
    final turn = studentTurn(room.queueState?.queue, room.currentUserId);
    switch (turn.kind) {
      case StudentTurnKind.reciting:
        return LiveRoomStanding.reciting;
      case StudentTurnKind.chosen:
        return LiveRoomStanding.chosen;
      case StudentTurnKind.waiting when turn.isNext:
        return LiveRoomStanding.next;
      default:
    }
  }
  return switch (room.microphoneNotice) {
    MicrophoneNotice.muted => LiveRoomStanding.muted,
    MicrophoneNotice.interrupted => LiveRoomStanding.audioTaken,
    _ => LiveRoomStanding.listening,
  };
}
