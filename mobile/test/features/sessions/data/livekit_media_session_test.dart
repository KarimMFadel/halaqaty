// The SDK marks event emission internal; emitting is how a room reports it.
// ignore_for_file: invalid_use_of_internal_member
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/sessions/data/livekit_media_session.dart';
import 'package:halaqaty_mobile/features/sessions/domain/media_connection.dart';
import 'package:livekit_client/livekit_client.dart';

void main() {
  late _FakeRoom room;
  late LiveKitMediaSession session;

  setUp(() {
    session =
        LiveKitMediaSession(createRoom: (options) => room = _FakeRoom(options));
  });

  test('connecting publishes nothing and leaves the microphone off', () async {
    await session.connect(_connection);

    expect(room.connectedEndpoint, _connection.endpoint);
    expect(room.participant.commands, isEmpty);
    expect(session.microphoneEnabled.value, isFalse);
  });

  test('the first connect does not disconnect a room that never connected',
      () async {
    await session.connect(_connection);

    expect(room.log, ['connect']);
  });

  test('a retry after a failed connect does not fail on its own cleanup',
      () async {
    room.connectFailure = StateError('unreachable');
    await expectLater(session.connect(_connection), throwsStateError);
    // What the SDK does off a live connection: wait, then fail.
    room.connectFailure = null;
    room.disconnectGate = Completer<void>();

    await session.connect(_connection);

    expect(session.connected.value, isTrue);
  });

  test('captures without any voice processing and sends at least 48 kbps', () {
    final capture = room.roomOptions.defaultAudioCaptureOptions;

    expect(
        {
          'noiseSuppression': capture.noiseSuppression,
          'echoCancellation': capture.echoCancellation,
          'autoGainControl': capture.autoGainControl,
          'voiceIsolation': capture.voiceIsolation,
          'typingNoiseDetection': capture.typingNoiseDetection,
          'highPassFilter': capture.highPassFilter,
        }.values,
        everyElement(isFalse));
    final constraints = capture.toMediaConstraintsMap()['optional'] as List;
    expect(constraints, isNotEmpty);
    for (final constraint in constraints.cast<Map<String, dynamic>>()) {
      expect(constraint.values.single, isFalse, reason: '$constraint');
    }
    expect(room.roomOptions.defaultAudioPublishOptions.encoding?.maxBitrate,
        greaterThanOrEqualTo(48000));
  });

  test('turning the microphone on and off reports the published state',
      () async {
    await session.connect(_connection);

    await session.setMicrophoneEnabled(true);
    expect(session.microphoneEnabled.value, isTrue);

    await session.setMicrophoneEnabled(false);
    expect(session.microphoneEnabled.value, isFalse);
  });

  test('closing is reported at once, before the SDK updates its own flag',
      () async {
    await session.connect(_connection);
    await session.setMicrophoneEnabled(true);
    room.participant.updatesFlagLate = true;

    await session.setMicrophoneEnabled(false);

    expect(session.microphoneEnabled.value, isFalse);
  });

  test('a remote mute turns the reported microphone off', () async {
    await session.connect(_connection);
    await session.setMicrophoneEnabled(true);

    room.participant.isOn = false;
    room.events.emit(TrackMutedEvent(
        participant: room.participant, publication: _FakePublication()));
    await pumpEventQueue();

    expect(session.microphoneEnabled.value, isFalse);
  });

  test('an automatic reconnect keeps the microphone as it was', () async {
    await session.connect(_connection);
    await session.setMicrophoneEnabled(true);
    final changes = <bool>[];
    session.microphoneEnabled
        .addListener(() => changes.add(session.microphoneEnabled.value));

    // A full restart briefly has no published track while it publishes again.
    room.participant.isOn = false;
    room.events.emit(const RoomReconnectingEvent());
    await pumpEventQueue();
    room.participant.isOn = true;
    room.events.emit(const RoomReconnectedEvent());
    await pumpEventQueue();

    expect(session.microphoneEnabled.value, isTrue);
    expect(changes, isEmpty);
    expect(room.participant.commands, [true]);
  });

  test("someone else's mute during a reconnect does not report it closed",
      () async {
    await session.connect(_connection);
    await session.setMicrophoneEnabled(true);

    room.participant.isOn = false;
    room.events.emit(TrackMutedEvent(
        participant: _OtherParticipant(), publication: _FakePublication()));
    await pumpEventQueue();

    expect(session.microphoneEnabled.value, isTrue);
  });

  test('losing the room for good reports the microphone off', () async {
    await session.connect(_connection);
    await session.setMicrophoneEnabled(true);

    expect(session.connected.value, isTrue);

    room.participant.isOn = false;
    room.events.emit(RoomDisconnectedEvent());
    await pumpEventQueue();

    expect(session.microphoneEnabled.value, isFalse);
    expect(session.connected.value, isFalse);
  });

  test('tells an entry on another device from any other loss', () async {
    await session.connect(_connection);
    room.events.emit(
        RoomDisconnectedEvent(reason: DisconnectReason.duplicateIdentity));
    await pumpEventQueue();
    expect(session.isOnOtherDevice, isTrue);
    expect(session.wasRemoved, isFalse);

    await session.connect(_connection);
    expect(session.isOnOtherDevice, isFalse);
    room.events.emit(RoomDisconnectedEvent(
        reason: DisconnectReason.reconnectAttemptsExceeded));
    await pumpEventQueue();
    expect(session.isOnOtherDevice, isFalse);
  });

  test('opening before connecting fails instead of doing nothing', () async {
    room.isInRoom = false;

    await expectLater(session.setMicrophoneEnabled(true), throwsStateError);
    await session.setMicrophoneEnabled(false);
  });

  test('leaving stops capture even when the server never answers', () async {
    await session.connect(_connection);
    await session.setMicrophoneEnabled(true);
    room.disconnectGate = Completer<void>();

    final leaving = session.disconnect();
    await pumpEventQueue();
    expect(room.participant.isOn, isFalse);

    room.disconnectGate!.completeError(TimeoutException('no answer'));
    await expectLater(leaving, throwsA(isA<TimeoutException>()));
    expect(session.microphoneEnabled.value, isFalse);
    expect(session.connected.value, isFalse);
  });

  test('a rejoin waits for the disconnect already in progress', () async {
    await session.connect(_connection);
    room.log.clear();
    room.disconnectGate = Completer<void>();

    final leaving = session.disconnect();
    final joining = session.connect(_connection);
    await pumpEventQueue();
    expect(room.log, ['disconnect']);

    room.disconnectGate!.complete();
    await Future.wait([leaving, joining]);
    expect(room.log, ['disconnect', 'connect']);
  });
}

final _connection = MediaConnection(
  endpoint: 'wss://media.example',
  credential: 'credential',
  expiresAt: DateTime.utc(2026, 12, 19),
);

class _FakeRoom extends Fake implements Room {
  _FakeRoom(this.roomOptions);

  @override
  final RoomOptions roomOptions;
  @override
  final events = EventsEmitter<RoomEvent>();
  final participant = _FakeLocalParticipant();
  final log = <String>[];
  bool isInRoom = true;
  Object? connectFailure;
  @override
  ConnectionState connectionState = ConnectionState.disconnected;
  String? connectedEndpoint;
  Completer<void>? disconnectGate;

  @override
  LocalParticipant? get localParticipant => isInRoom ? participant : null;

  @override
  EventsListener<RoomEvent> createListener({bool synchronized = false}) =>
      EventsListener<RoomEvent>(events, synchronized: synchronized);

  @override
  Future<void> connect(String url, String token,
      {ConnectOptions? connectOptions,
      RoomOptions? roomOptions,
      FastConnectOptions? fastConnectOptions}) async {
    log.add('connect');
    connectedEndpoint = url;
    // Fast-connect options could publish a microphone during the handshake.
    expect(fastConnectOptions, isNull);
    if (connectFailure case final failure?) throw failure;
    connectionState = ConnectionState.connected;
  }

  @override
  Future<void> disconnect() async {
    log.add('disconnect');
    await disconnectGate?.future;
    participant.isOn = false;
  }
}

class _FakeLocalParticipant extends Fake implements LocalParticipant {
  final commands = <bool>[];
  bool isOn = false;
  bool updatesFlagLate = false;

  @override
  bool isMicrophoneEnabled() => isOn;

  @override
  Future<LocalTrackPublication?> setMicrophoneEnabled(bool enabled,
      {AudioCaptureOptions? audioCaptureOptions}) async {
    // Passing options here would replace the room's recitation options.
    expect(audioCaptureOptions, isNull);
    commands.add(enabled);
    if (!updatesFlagLate) isOn = enabled;
    return _FakePublication();
  }

  @override
  Future<void> unpublishAllTracks(
      {bool notify = true, bool? stopOnUnpublish}) async {
    isOn = false;
  }
}

class _FakePublication extends Fake implements LocalTrackPublication {}

class _OtherParticipant extends Fake implements RemoteParticipant {}
