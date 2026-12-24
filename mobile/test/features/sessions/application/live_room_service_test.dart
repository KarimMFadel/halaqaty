import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/audio/live_room_service.dart';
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
    late FakeRoomApi api;
    late FakeLiveRoomService service;
    late SessionRoomController room;
    late bool isDisposed;
    late bool isHidden;

    setUp(() async {
      media = FakeMicrophoneMedia();
      permission = FakeMicrophonePermission();
      realtime = FakeRoomRealtime();
      api = FakeRoomApi();
      service = FakeLiveRoomService();
      isDisposed = false;
      isHidden = false;
      room = fakeRoomController(
          api: api,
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

    test('a press reaches the room of its own session only', () async {
      final presses = <LiveRoomCommand>[];
      room.noticePresses.listen(presses.add);
      service
        ..press(LiveRoomCommand.open, sessionId: 'another-session')
        ..press(LiveRoomCommand.close, sessionId: roomSessionId);
      await pumpEventQueue();
      expect(presses, [LiveRoomCommand.close]);
      expect(media.microphoneCommands, isEmpty, reason: 'the room acts');
    });

    test('a press is dropped while the app is hidden, and after leaving',
        () async {
      final presses = <LiveRoomCommand>[];
      room.noticePresses.listen(presses.add);
      isHidden = true;
      service.press(LiveRoomCommand.open, sessionId: roomSessionId);
      await pumpEventQueue();
      isHidden = false;
      await room.leave();
      service.press(LiveRoomCommand.open, sessionId: roomSessionId);
      await pumpEventQueue();
      expect(presses, isEmpty);
    });

    test('new words alone never ask the phone for the microphone', () async {
      await room.openMicrophone();
      service.updates.clear();
      final shows = service.shows;
      isHidden = true;
      service.keepsMicrophone = false;
      realtime.emit(speakRequest('ask-1'));
      room.dismissSpeakRequest();
      await pumpEventQueue();

      expect(service.updates.map((notice) => notice.standing), [
        LiveRoomStanding.askedByTeacher,
        LiveRoomStanding.listening,
      ]);
      expect(service.shows, shows);
      expect(media.microphoneCommands, [true]);
    });

    test('the same words are not sent again', () async {
      final updates = service.updates.length;
      room.setVoiceBusy(false);
      realtime
          .emit(const LockChangedEvent(sessionId: roomSessionId, locked: true));
      await pumpEventQueue();
      expect(service.updates.length, updates);
    });

    test('a refused press says why and does not open later', () async {
      room.setVoiceBusy(true);
      await room.openMicrophone(fromNotification: true);
      expect(room.state.microphoneNotice, MicrophoneNotice.refusedVoiceMessage);
      room.setVoiceBusy(false);
      await pumpEventQueue();
      expect(room.state.microphoneNotice, isNull);
      expect(media.microphoneCommands, isEmpty);

      await room.openMicrophone(fromNotification: true);
      expect(room.state.isMicrophoneOn, isTrue);
    });

    test('a press says that the microphone is opening, then nothing more',
        () async {
      media.microphoneGate = Completer<void>();
      final opening = room.openMicrophone(fromNotification: true);
      expect(room.state.microphoneNotice, MicrophoneNotice.opening);
      media.microphoneGate!.complete();
      await opening;
      expect(room.state.microphoneNotice, isNull);
    });

    test('without a connection a press is refused until it returns', () async {
      await realtime.drop();
      await pumpEventQueue();
      expect(service.shown?.standing, LiveRoomStanding.reconnecting);
      expect(service.shown?.button, isNull);

      await room.openMicrophone(fromNotification: true);
      expect(room.state.microphoneNotice, MicrophoneNotice.refusedOffline);
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      expect(room.state.status, SessionRoomStatus.connected);
      expect(room.state.microphoneNotice, isNull);
      expect(service.shown?.button, LiveRoomCommand.open);
      expect(media.microphoneCommands, isEmpty);
    });

    test('audio that cannot be connected again removes it', () async {
      media.connectError = StateError('no audio');
      await room.join(roomSessionId);
      expect(room.state.status, SessionRoomStatus.error);
      expect(service.shown, isNull);
    });

    test('each failed reconnect says nothing new', () async {
      api.participantsError = StateError('offline');
      await realtime.drop();
      service.updates.clear();
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      expect(service.updates, isEmpty);
      expect(service.shown?.standing, LiveRoomStanding.reconnecting);
    });

    test('a connection lost during the permission prompt refuses the press',
        () async {
      permission.promptGate = Completer<void>();
      final opening = room.openMicrophone(fromNotification: true);
      await pumpEventQueue();
      await realtime.drop();
      permission.promptGate!.complete();
      await opening;
      expect(media.microphoneCommands, isEmpty);
      expect(room.state.microphoneNotice, MicrophoneNotice.refusedOffline);
    });

    test('a refusal does not outlive a manual reconnect', () async {
      media.connectGate = Completer<void>();
      final joining = room.join(roomSessionId);
      await pumpEventQueue();
      await room.openMicrophone(fromNotification: true);
      expect(room.state.microphoneNotice, MicrophoneNotice.refusedOffline);
      media.connectGate!.complete();
      await joining;
      expect(room.state.status, SessionRoomStatus.connected);
      expect(room.state.microphoneNotice, isNull);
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
