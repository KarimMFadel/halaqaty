import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/audio/audio_interruptions.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';

import '../../../helpers/fake_session_media.dart';
import '../../../helpers/fake_session_room.dart';

void main() {
  group('F-020 T041: a call or another app takes the audio', () {
    late FakeMicrophoneMedia media;
    late _FakeInterruptions phone;
    late SessionRoomController room;

    setUp(() async {
      media = FakeMicrophoneMedia();
      phone = _FakeInterruptions();
      room = SessionRoomController(
        FakeRoomApi(),
        () async => (token: 'token', sessionId: 'backend-session'),
        media,
        realtime: FakeRoomRealtime(),
        microphonePermission: FakeMicrophonePermission(),
        currentUserId: 'me',
        interruptions: phone,
      );
      await room.join(roomSessionId);
    });
    tearDown(() => room.dispose());

    test('closes the microphone once, says why, and never reopens it',
        () async {
      await room.openMicrophone();
      phone.take();
      phone.take();
      await pumpEventQueue();

      expect(media.microphoneCommands, [true, false]);
      expect(room.state.isMicrophoneOn, isFalse);
      expect(room.state.microphoneNotice, MicrophoneNotice.interrupted);

      // The call ends: nothing reopens it.
      await pumpEventQueue();
      expect(media.microphoneCommands, [true, false]);
    });

    test('with the microphone off, nothing changes', () async {
      phone.take();
      await pumpEventQueue();
      expect(media.microphoneCommands, isEmpty);
      expect(room.state.microphoneNotice, isNull);
    });

    test(
        'our own voice message taking the audio does not close it, and the '
        'audio is asked for again after it', () async {
      await room.openMicrophone();
      // The gate closes it first; the event that follows is our own player.
      room.setVoiceBusy(true);
      await room.closeMicrophoneForVoice();
      final reclaimsBefore = phone.reclaims;
      phone.take();
      await pumpEventQueue();
      expect(room.state.microphoneNotice, MicrophoneNotice.voiceMessage);

      room.setVoiceBusy(false);
      expect(phone.reclaims, reclaimsBefore + 1);
    });

    test('the audio is asked for again once the microphone opens', () async {
      await room.openMicrophone();
      expect(phone.reclaims, 1);
    });

    test('a loss while the microphone is opening is the media library',
        () async {
      media.microphoneGate = Completer<void>();
      final opening = room.openMicrophone();
      await pumpEventQueue();
      phone.take();
      await pumpEventQueue();
      media.microphoneGate!.complete();
      await opening;
      expect(room.state.isMicrophoneOn, isTrue);
    });

    test('short sounds send nothing, so the microphone stays open', () async {
      // The phone reports only a real loss; a lowered volume is not sent.
      await room.openMicrophone();
      await pumpEventQueue();
      expect(room.state.isMicrophoneOn, isTrue);
    });

    test('while it still holds the audio, opening is refused and says why',
        () async {
      phone.isHeld = true;
      await room.openMicrophone();
      expect(media.microphoneCommands, isEmpty);
      expect(room.state.isMicrophonePending, isFalse);
      expect(room.state.microphoneNotice, MicrophoneNotice.refusedAudioInUse);

      phone.isHeld = false;
      await pumpEventQueue();
      expect(media.microphoneCommands, isEmpty, reason: 'it never waits');
      await room.openMicrophone();
      expect(room.state.isMicrophoneOn, isTrue);
      expect(room.state.microphoneNotice, isNull);
    });

    test('leaving stops watching', () async {
      expect(phone.listening, isTrue);
      await room.leave();
      expect(phone.listening, isFalse);
    });
  });
}

class _FakeInterruptions implements AudioInterruptions {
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
