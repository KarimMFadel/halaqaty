import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Tells the live room when a call or another app takes the phone's audio,
/// without any phone permission (F-020 FR-017, research item 7).
///
/// Short notification sounds, which only ask others to lower their volume,
/// are not reported. Our own voice messages are, on Android, so the room
/// ignores what arrives while the voice-message gate is busy.
abstract interface class AudioInterruptions {
  /// One event each time the audio is taken. Listening starts watching; on
  /// Android it also asks for the audio, which is how a loss is noticed.
  Stream<void> get taken;

  /// Asks for the audio again, after our own voice message took it and
  /// before the microphone opens. Does nothing where that is not needed.
  Future<void> reclaim();

  /// Whether a call or another app holds the audio now, so that a microphone
  /// must not open. False where the phone cannot tell, as on iPhone today.
  Future<bool> isTaken();
}

/// [AudioInterruptions] over the channels in `MainActivity.kt` and
/// `AppDelegate.swift`.
class PlatformAudioInterruptions implements AudioInterruptions {
  const PlatformAudioInterruptions();

  static const _events = EventChannel('halaqaty/audio_interruptions');
  static const _methods = MethodChannel('halaqaty/audio_focus');

  @override
  Stream<void> get taken => _events.receiveBroadcastStream().handleError(
        // A phone without the channel still closes the microphone when the
        // app is hidden.
        (Object error) => debugPrint('Audio interruptions: $error'),
        test: (error) =>
            error is MissingPluginException || error is PlatformException,
      );

  @override
  Future<void> reclaim() async {
    try {
      await _methods.invokeMethod<void>('reclaim');
    } on MissingPluginException {
      // iPhone has nothing to ask for.
    } on PlatformException catch (error) {
      debugPrint('Audio focus: ${error.code}');
    }
  }

  @override
  Future<bool> isTaken() async {
    try {
      return await _methods.invokeMethod<bool>('isTaken') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (error) {
      debugPrint('Audio focus: ${error.code}');
      return false;
    }
  }
}

final audioInterruptionsProvider =
    Provider<AudioInterruptions>((ref) => const PlatformAudioInterruptions());
