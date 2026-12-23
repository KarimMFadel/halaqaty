import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/sessions/application/microphone_permission.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/data/realtime_session_client.dart';

import '../../../helpers/fake_session_media.dart';
import '../../../helpers/fake_session_room.dart';

void main() {
  group('F-020 FR-017a: the notification of a live session', () {
    late FakeMicrophoneMedia media;
    late FakeMicrophonePermission permission;
    late FakeRoomRealtime realtime;
    late FakeLiveRoomService service;
    late SessionRoomController room;
    late bool isDisposed;
    late bool isHidden;

    setUp(() async {
      media = FakeMicrophoneMedia();
      permission = FakeMicrophonePermission();
      realtime = FakeRoomRealtime();
      service = FakeLiveRoomService();
      isDisposed = false;
      isHidden = false;
      room = fakeRoomController(
          api: FakeRoomApi(),
          media: media,
          permission: permission,
          realtime: realtime,
          service: service,
          isAppHidden: () => isHidden);
      await room.join(roomSessionId);
    });
    tearDown(() {
      if (!isDisposed) room.dispose();
    });

    test('listening shows it, without claiming the microphone', () {
      expect(service.shownMicrophoneOpen, isFalse);
      expect(room.keepsMicrophoneWhenHidden, isFalse);
    });

    test('says the microphone is open before the capture starts', () async {
      media.microphoneGate = Completer<void>();
      final opening = room.openMicrophone();
      await pumpEventQueue();
      expect(service.shownMicrophoneOpen, isTrue);
      expect(room.state.isMicrophoneOn, isFalse);

      media.microphoneGate!.complete();
      await opening;
      expect(room.keepsMicrophoneWhenHidden, isTrue);
    });

    test('a refused permission never claims the microphone', () async {
      permission.access = MicrophoneAccess.denied;
      await room.openMicrophone();
      expect(service.claims, isEmpty);
    });

    test('a microphone that fails to open is not left claimed', () async {
      media.microphoneError = StateError('busy');
      await room.openMicrophone();
      await pumpEventQueue();
      expect(service.shownMicrophoneOpen, isFalse);
      expect(room.keepsMicrophoneWhenHidden, isFalse);
    });

    test('its mute action closes the microphone and listening goes on',
        () async {
      await room.openMicrophone();
      service.tapMute();
      await pumpEventQueue();

      expect(media.microphoneCommands, [true, false]);
      expect(service.shownMicrophoneOpen, isFalse);
      expect(room.keepsMicrophoneWhenHidden, isFalse);
      expect(media.isConnected, isTrue);
    });

    test('a manager muting this person is shown', () async {
      await room.openMicrophone();
      media.microphoneEnabled.value = false;
      await pumpEventQueue();
      expect(service.shownMicrophoneOpen, isFalse);
    });

    test('a microphone that comes back after a reconnect is shown again',
        () async {
      await room.openMicrophone();
      media.microphoneEnabled.value = false;
      await pumpEventQueue();
      isHidden = true;
      media.microphoneEnabled.value = true;
      await pumpEventQueue();

      expect(service.shownMicrophoneOpen, isTrue);
      expect(room.state.isMicrophoneOn, isTrue);
    });

    test('one that comes back unseen while the app is hidden is closed',
        () async {
      await room.openMicrophone();
      media.microphoneEnabled.value = false;
      await pumpEventQueue();
      isHidden = true;
      service.keepsMicrophone = false;
      media.microphoneEnabled.value = true;
      await pumpEventQueue();

      expect(media.microphoneCommands, [true, false]);
      expect(service.shownMicrophoneOpen, isFalse);
    });

    test('a microphone still opening is not kept when the phone locks',
        () async {
      media.microphoneGate = Completer<void>();
      final opening = room.openMicrophone();
      await pumpEventQueue();
      expect(service.shownMicrophoneOpen, isTrue);
      expect(room.keepsMicrophoneWhenHidden, isFalse);
      media.microphoneGate!.complete();
      await opening;
    });

    test('a notification refused while hidden is asked for again', () async {
      service.keepsMicrophone = false;
      await room.openMicrophone();
      service.keepsMicrophone = true;
      room.appShown();
      await pumpEventQueue();
      expect(room.keepsMicrophoneWhenHidden, isTrue);
    });

    test('leaving on a dead network removes it once the microphone stops',
        () async {
      await room.openMicrophone();
      media.disconnectGate = Completer<void>();
      unawaited(room.leave());
      await pumpEventQueue();
      expect(service.shownMicrophoneOpen, isTrue);

      media.microphoneEnabled.value = false;
      await pumpEventQueue();
      expect(service.shownMicrophoneOpen, isNull);
      media.disconnectGate!.complete();
      await pumpEventQueue();
      expect(service.stops, 1);
    });

    for (final (name, end) in <(String, Future<void> Function())>[
      ('leaving', () => room.leave()),
      ('being removed', () => media.remove()),
      (
        'the session ending',
        () async =>
            realtime.emit(const SessionEndedEvent(sessionId: roomSessionId))
      ),
      (
        'losing the room',
        () async {
          isDisposed = true;
          room.dispose();
        }
      ),
    ]) {
      test('$name removes it with the microphone open', () async {
        await room.openMicrophone();
        await end();
        await pumpEventQueue();
        expect(service.shownMicrophoneOpen, isNull);
        expect(service.stops, 1);
        expect(media.isConnected, isFalse);
      });
    }
  });
}
