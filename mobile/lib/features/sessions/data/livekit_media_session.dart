import 'package:flutter/foundation.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:halaqaty_mobile/features/sessions/application/media_session.dart';
import 'package:halaqaty_mobile/features/sessions/domain/media_connection.dart';

/// Recitation audio per constitution section V: no voice processing, because
/// it distorts tajweed, and Opus at no less than 48 kbps.
const _recitationRoomOptions = RoomOptions(
  defaultAudioCaptureOptions: AudioCaptureOptions(
    noiseSuppression: false,
    echoCancellation: false,
    autoGainControl: false,
    voiceIsolation: false,
    typingNoiseDetection: false,
    highPassFilter: false,
  ),
  defaultAudioPublishOptions: AudioPublishOptions(
    encoding: AudioEncoding(maxBitrate: 48000),
  ),
);

/// The only mobile file allowed to import LiveKit SDK types (ADR-015).
class LiveKitMediaSession implements MediaSession {
  /// [createRoom] is a test seam; production uses the SDK [Room].
  LiveKitMediaSession({Room Function(RoomOptions options)? createRoom})
      : _room = createRoom?.call(_recitationRoomOptions) ??
            Room(roomOptions: _recitationRoomOptions) {
    _room.createListener()
      ..on<LocalTrackPublishedEvent>((_) => _syncMicrophone())
      ..on<LocalTrackUnpublishedEvent>((_) => _syncMicrophone())
      ..on<TrackMutedEvent>((event) => _syncOwnMicrophone(event.participant))
      ..on<TrackUnmutedEvent>((event) => _syncOwnMicrophone(event.participant))
      ..on<RoomReconnectedEvent>((_) => _syncMicrophone())
      ..on<ParticipantConnectedEvent>((_) => _participantChanges.value++)
      ..on<ParticipantDisconnectedEvent>((_) => _participantChanges.value++)
      ..on<RoomDisconnectedEvent>((event) {
        _wasRemoved = event.reason == DisconnectReason.participantRemoved;
        _isOnOtherDevice = event.reason == DisconnectReason.duplicateIdentity;
        _connected.value = false;
        _syncMicrophone();
      });
  }

  final Room _room;
  final _microphoneEnabled = ValueNotifier(false);
  final _connected = ValueNotifier(false);
  final _participantChanges = ValueNotifier(0);
  bool _wasRemoved = false;
  bool _isOnOtherDevice = false;
  Future<void>? _disconnecting;
  bool _hasTriedToConnect = false;

  @override
  ValueListenable<bool> get microphoneEnabled => _microphoneEnabled;

  @override
  ValueListenable<bool> get connected => _connected;

  @override
  ValueListenable<int> get participantChanges => _participantChanges;

  @override
  bool get wasRemoved => _wasRemoved;

  @override
  bool get isOnOtherDevice => _isOnOtherDevice;

  @override
  Future<void> connect(MediaConnection connection) async {
    await disconnect();
    _wasRemoved = false;
    _isOnOtherDevice = false;
    _hasTriedToConnect = true;
    await _room.connect(connection.endpoint, connection.credential);
    _connected.value = true;
  }

  /// Shares one in-flight disconnect, so a quick rejoin cannot be torn down by
  /// the cleanup of the connection it replaces.
  @override
  Future<void> disconnect() => _disconnecting ??= _disconnect();

  Future<void> _disconnect() async {
    try {
      await _stopCapture();
      _syncMicrophone();
      await _disconnectRoom();
    } finally {
      _disconnecting = null;
      _connected.value = false;
      _syncMicrophone();
    }
  }

  /// Off a live connection, the SDK waits ten seconds for an event it has
  /// already sent and then fails, which would fail the connect that follows.
  Future<void> _disconnectRoom() async {
    if (!_hasTriedToConnect) return;
    if (_room.connectionState == ConnectionState.connected) {
      await _room.disconnect();
      return;
    }
    await _room
        .disconnect()
        .timeout(const Duration(seconds: 1), onTimeout: () {});
  }

  /// The SDK stops the microphone only after the server confirms leaving, which
  /// can take ten seconds on a dead network. Unpublishing stops it first.
  Future<void> _stopCapture() async {
    try {
      await _room.localParticipant
          ?.unpublishAllTracks()
          .timeout(const Duration(seconds: 2));
    } catch (error) {
      debugPrint('Unpublishing audio failed: ${error.runtimeType}');
    }
  }

  @override
  Future<void> setMicrophoneEnabled(bool enabled) async {
    final participant = _room.localParticipant;
    if (participant == null) {
      if (enabled) throw StateError('Media session is not connected');
      return;
    }
    final publication = await participant.setMicrophoneEnabled(enabled);
    // The SDK updates its own flag a moment later, which would look like
    // someone else muting this person.
    _microphoneEnabled.value = enabled && publication != null;
  }

  /// While the SDK reconnects, this person's own track is briefly missing, and
  /// someone else's mute must not report their microphone as closed.
  void _syncOwnMicrophone(Participant participant) {
    if (identical(participant, _room.localParticipant)) _syncMicrophone();
  }

  void _syncMicrophone() => _microphoneEnabled.value =
      _room.localParticipant?.isMicrophoneEnabled() ?? false;
}
