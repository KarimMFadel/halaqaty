import 'package:flutter/foundation.dart';
import 'package:halaqaty_mobile/features/sessions/domain/media_connection.dart';

/// Provider-neutral audio session boundary consumed by room state/UI.
abstract interface class MediaSession {
  /// Joins as a listener. Never publishes the microphone (XF-005).
  Future<void> connect(MediaConnection connection);
  Future<void> disconnect();
  Future<void> setMicrophoneEnabled(bool enabled);

  /// Whether the local microphone is really being sent, including changes made
  /// remotely, such as a manager's mute.
  ValueListenable<bool> get microphoneEnabled;

  /// Whether audio is connected. Automatic reconnects do not change it; it
  /// turns false when the connection is closed or lost for good.
  ValueListenable<bool> get connected;

  /// Counts arrivals and departures of other people, so that the room can
  /// read again who is present. Nothing else announces them.
  ValueListenable<int> get participantChanges;

  /// Whether the last connection ended because this person was removed.
  bool get wasRemoved;

  /// Whether the last connection ended because this person entered the session
  /// on another device. Coming back by itself would end that one in turn.
  bool get isOnOtherDevice;
}
