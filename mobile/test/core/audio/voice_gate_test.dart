import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/audio/voice_gate.dart';

void main() {
  group('F-020 T036: the voice-message gate', () {
    test('with nothing registered a token is granted at once', () async {
      final gate = VoiceGate();
      final token = await gate.acquire();
      expect(token, isNotNull);
      expect(gate.isBusy, isTrue);
      token!.release();
      expect(gate.isBusy, isFalse);
    });

    test('it is busy before the room is asked to close, and waits for it',
        () async {
      final gate = VoiceGate();
      final closing = Completer<bool>();
      var busyWhenAsked = false;
      gate.register(() {
        busyWhenAsked = gate.isBusy;
        return closing.future;
      });

      var granted = false;
      final taking = gate.acquire().then((token) {
        granted = true;
        return token;
      });
      await Future<void>.delayed(Duration.zero);
      expect(busyWhenAsked, isTrue, reason: 'nothing may reopen meanwhile');
      expect(granted, isFalse, reason: 'recording waits for the close');

      closing.complete(true);
      expect(await taking, isNotNull);
    });

    test('two holders keep it busy until both are released', () async {
      final gate = VoiceGate();
      final changes = <bool>[];
      gate.addListener(() => changes.add(gate.isBusy));
      final first = (await gate.acquire())!;
      final second = (await gate.acquire())!;
      first.release();
      first.release();
      expect(gate.isBusy, isTrue, reason: 'releasing twice counts once');
      second.release();
      expect(gate.isBusy, isFalse);
      expect(changes, [true, false]);
    });

    for (final failure in ['refused', 'threw']) {
      test('a room that could not close ($failure) grants nothing', () async {
        final gate = VoiceGate();
        gate.register(() async {
          if (failure == 'threw') throw StateError('media');
          return false;
        });
        expect(await gate.acquire(), isNull);
        expect(gate.isBusy, isFalse);
      });
    }

    test('a room that left is no longer asked', () async {
      final gate = VoiceGate();
      var asked = 0;
      final leave = gate.register(() async {
        asked++;
        return true;
      });
      (await gate.acquire())!.release();
      leave();
      (await gate.acquire())!.release();
      expect(asked, 1);
    });
  });
}
