import 'package:flutter/foundation.dart';

/// Where the person stands in a live session, as its notification says it.
enum LiveRoomStanding {
  reconnecting,
  disconnected,
  askedByTeacher,
  askedBySupervisor,

  /// Asked by a role that this version does not know.
  asked,
  reciting,
  chosen,
  next,
  muted,

  /// A call or another app took the audio.
  audioTaken,
  listening,
}

/// What a press on the notification asks for: only the session page, or the
/// microphone too.
enum LiveRoomCommand { show, open, close }

/// One press, for one session only.
typedef LiveRoomPress = ({LiveRoomCommand command, String sessionId});

/// What the lasting notification of a live session says. It names no circle
/// and no person (F-020 FR-017a).
@immutable
class LiveRoomNotice {
  const LiveRoomNotice({
    required this.sessionId,
    required this.standing,
    required this.microphoneOpen,
    this.voiceMessage = false,
    this.button,
  });

  final String sessionId;
  final LiveRoomStanding standing;
  final bool microphoneOpen;

  /// Whether a voice message holds the sound.
  final bool voiceMessage;

  /// The one button, or null when the microphone cannot change now.
  final LiveRoomCommand? button;

  @override
  bool operator ==(Object other) =>
      other is LiveRoomNotice &&
      other.sessionId == sessionId &&
      other.standing == standing &&
      other.microphoneOpen == microphoneOpen &&
      other.voiceMessage == voiceMessage &&
      other.button == button;

  @override
  int get hashCode =>
      Object.hash(sessionId, standing, microphoneOpen, voiceMessage, button);
}
