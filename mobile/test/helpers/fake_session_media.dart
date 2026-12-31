import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:halaqaty_mobile/core/audio/audio_interruptions.dart';
import 'package:halaqaty_mobile/core/audio/live_room_service.dart';
import 'package:halaqaty_mobile/features/sessions/application/media_session.dart';
import 'package:halaqaty_mobile/features/sessions/application/microphone_permission.dart';
import 'package:halaqaty_mobile/features/sessions/domain/media_connection.dart';

/// Media boundary whose microphone behaves like a real one: off after every
/// connect or disconnect, and changeable from outside like a manager's mute.
class FakeMicrophoneMedia implements MediaSession {
  @override
  final ValueNotifier<int> participantChanges = ValueNotifier(0);

  @override
  bool wasRemoved = false;

  @override
  bool isOnOtherDevice = false;

  /// Ends the connection as a teacher's removal does.
  Future<void> remove() async {
    wasRemoved = true;
    isConnected = false;
    connected.value = false;
    microphoneEnabled.value = false;
  }

  @override
  final ValueNotifier<bool> microphoneEnabled = ValueNotifier(false);

  @override
  final ValueNotifier<bool> connected = ValueNotifier(false);

  int connections = 0;

  /// The credential of every connect, in order.
  final List<String> credentials = [];
  int disconnections = 0;
  bool isConnected = false;
  final List<bool> microphoneCommands = [];
  Object? microphoneError;

  /// Holds the next connect open when set.
  Completer<void>? connectGate;

  /// Fails every connect when set.
  Object? connectError;

  /// Holds disconnects open when set.
  Completer<void>? disconnectGate;

  /// Holds microphone commands open when set.
  Completer<void>? microphoneGate;

  @override
  Future<void> connect(MediaConnection connection) async {
    connections++;
    credentials.add(connection.credential);
    microphoneEnabled.value = false;
    await connectGate?.future;
    if (connectError case final error?) throw error;
    isConnected = true;
    connected.value = true;
  }

  @override
  Future<void> disconnect() async {
    disconnections++;
    await disconnectGate?.future;
    isConnected = false;
    connected.value = false;
    microphoneEnabled.value = false;
  }

  @override
  Future<void> setMicrophoneEnabled(bool enabled) async {
    microphoneCommands.add(enabled);
    await microphoneGate?.future;
    final error = microphoneError;
    if (error != null) throw error;
    microphoneEnabled.value = enabled;
  }
}

/// A phone whose lasting notification can be watched, and which can refuse
/// to keep the microphone.
class FakeLiveRoomService implements LiveRoomService {
  final _presses = StreamController<LiveRoomPress>.broadcast();
  bool keepsMicrophone = true;

  /// What the notification says; null when there is none.
  LiveRoomNotice? shown;

  /// What it says about the microphone; null when there is none.
  bool? get shownMicrophoneOpen => shown?.microphoneOpen;
  int stops = 0;

  /// Every time the notification said the microphone is open.
  final claims = <bool>[];

  /// How often the phone was asked for the session or the microphone.
  int shows = 0;

  /// Every change of words alone, in order.
  final updates = <LiveRoomNotice>[];

  /// Presses the notification, as it arrives after the unlock.
  void press(LiveRoomCommand command, {required String sessionId}) =>
      _presses.add((command: command, sessionId: sessionId));

  @override
  Future<bool> show(LiveRoomNotice notice) async {
    shows++;
    shown = notice;
    if (notice.microphoneOpen) claims.add(true);
    return keepsMicrophone;
  }

  @override
  Future<void> update(LiveRoomNotice notice) async {
    shown = notice;
    updates.add(notice);
  }

  @override
  Future<void> stop() async {
    stops++;
    shown = null;
  }

  @override
  Stream<LiveRoomPress> get presses => _presses.stream;
}

class FakeMicrophonePermission implements MicrophonePermission {
  MicrophoneAccess access = MicrophoneAccess.granted;
  int requests = 0;
  int settingsOpened = 0;

  /// Holds the system prompt open when set.
  Completer<void>? promptGate;

  @override
  Future<MicrophoneAccess> request() async {
    requests++;
    await promptGate?.future;
    return access;
  }

  @override
  Future<void> openSettings() async => settingsOpened++;
}

class FakeAudioInterruptions implements AudioInterruptions {
  final _events = StreamController<void>.broadcast();
  int reclaims = 0;

  /// Whether a call or another app holds the audio.
  bool isHeld = false;

  bool get listening => _events.hasListener;

  void take() => _events.add(null);

  @override
  Stream<void> get taken => _events.stream;

  @override
  Future<void> reclaim() async => reclaims++;

  @override
  Future<bool> isTaken() async => isHeld;
}
