import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/audio/audio_interruptions.dart';

/// F-020 FR-017: whether the phone says that others hold the audio.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('halaqaty/audio_focus');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Future<bool> askPhone(Future<Object?> Function() answer) {
    messenger.setMockMethodCallHandler(channel, (call) {
      expect(call.method, 'isTaken');
      return answer();
    });
    return const PlatformAudioInterruptions().isTaken();
  }

  test('the answer of the phone is passed on', () async {
    expect(await askPhone(() async => true), isTrue);
    expect(await askPhone(() async => false), isFalse);
  });

  test('a phone that cannot tell does not block the microphone', () async {
    expect(await const PlatformAudioInterruptions().isTaken(), isFalse);
    expect(await askPhone(() async => throw PlatformException(code: 'x')),
        isFalse);
  });
}
