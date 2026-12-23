import 'dart:async';

import 'package:flutter/foundation.dart';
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
  final _mutes = StreamController<void>.broadcast();
  bool keepsMicrophone = true;

  /// What the notification says about the microphone; null when there is none.
  bool? shownMicrophoneOpen;
  int stops = 0;

  /// Every time the notification said the microphone is open.
  final claims = <bool>[];

  void tapMute() => _mutes.add(null);

  @override
  Future<bool> show({required bool microphoneOpen}) async {
    shownMicrophoneOpen = microphoneOpen;
    if (microphoneOpen) claims.add(true);
    return keepsMicrophone;
  }

  @override
  Future<void> stop() async {
    stops++;
    shownMicrophoneOpen = null;
  }

  @override
  Stream<void> get muteRequests => _mutes.stream;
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
