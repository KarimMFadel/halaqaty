import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/audio/voice_gate.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_media_access_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/voice_note_controller.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_media_api.dart';

void main() {
  group('F-020 T033/T036: playing a received voice message', () {
    late VoiceGate gate;
    late List<String> log;

    setUp(() {
      gate = VoiceGate();
      log = [];
      gate.register(() async {
        log.add('room closed');
        return true;
      });
    });

    ChatMediaAccessController message(_Player player) =>
        ChatMediaAccessController(
          renew: () async => ChatMediaAccess(
              url: 'https://media.example/voice',
              expiresAt: DateTime.utc(2030)),
          player: player,
          download: (_) async => null,
          gate: gate,
        );

    test('the room closes first and the sound returns when it ends', () async {
      final player = _Player();
      final controller = message(player);
      final playing = controller.play();
      await Future<void>.delayed(Duration.zero);
      expect(log, ['room closed']);
      expect(player.urls, hasLength(1));
      expect(gate.isBusy, isTrue);

      player.finish();
      await playing;
      expect(gate.isBusy, isFalse);
      controller.dispose();
    });

    test('two players keep the microphone shut until both end', () async {
      final first = _Player();
      final second = _Player();
      final a = message(first);
      final b = message(second);
      final playingA = a.play();
      final playingB = b.play();
      await Future<void>.delayed(Duration.zero);

      first.finish();
      await playingA;
      expect(gate.isBusy, isTrue);
      second.finish();
      await playingB;
      expect(gate.isBusy, isFalse);
      a.dispose();
      b.dispose();
    });

    test('a failure gives it back', () async {
      final player = _Player()..error = StateError('codec');
      final controller = message(player);
      await controller.play();
      expect(controller.state.phase, ChatMediaAccessPhase.failed);
      expect(gate.isBusy, isFalse);
      controller.dispose();
    });

    test('hiding the app while it loads stops it and gives it back', () async {
      final player = _Player();
      final controller = message(player);
      final playing = controller.play();
      await Future<void>.delayed(Duration.zero);

      // The chat stops playback when the app is hidden.
      await controller.stop();
      await playing;
      expect(gate.isBusy, isFalse);
      controller.dispose();
    });

    test('leaving the chat while playing gives it back', () async {
      final controller = message(_Player());
      unawaited(controller.play());
      await Future<void>.delayed(Duration.zero);
      controller.dispose();
      expect(gate.isBusy, isFalse);
    });
  });
}

/// Plays until [finish], or until disposed, like the real player.
class _Player implements PreviewPlayer {
  final urls = <String>[];
  Object? error;
  Completer<void> _playing = Completer<void>();

  void finish() {
    if (!_playing.isCompleted) _playing.complete();
  }

  @override
  Future<void> playUrlToCompletion(String url) async {
    urls.add(url);
    if (error != null) throw error!;
    _playing = Completer<void>();
    await _playing.future;
  }

  @override
  Future<void> playToCompletion(String filePath) => throw UnimplementedError();

  @override
  Stream<Duration> get positionStream => const Stream.empty();

  @override
  Future<void> dispose() async => finish();
}
