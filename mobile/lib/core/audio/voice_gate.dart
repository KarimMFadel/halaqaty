import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Lets a voice message ask for the sound without knowing about live
/// sessions (F-020 FR-017).
///
/// Whatever must stay quiet meanwhile, such as the live room's microphone,
/// registers a way to close itself. Each recording or playback holds a
/// [VoiceToken] until it ends; while any token is held, [isBusy] is true and
/// the registered side must not open again. With nothing registered, a token
/// is granted at once.
class VoiceGate extends ChangeNotifier {
  final _quieters = <Future<bool> Function()>[];
  int _held = 0;

  /// Whether a voice message is recording or playing.
  bool get isBusy => _held > 0;

  /// Registers [quiet], which closes something and returns whether it is
  /// confirmed closed. Returns the call that removes it.
  VoidCallback register(Future<bool> Function() quiet) {
    _quieters.add(quiet);
    return () => _quieters.remove(quiet);
  }

  /// Takes a token, then waits until everything registered is closed. Returns
  /// null, holding nothing, when something could not be confirmed closed.
  Future<VoiceToken?> acquire() async {
    // Held before closing, so nothing reopens while it closes.
    final token = VoiceToken._(this);
    if (++_held == 1) notifyListeners();
    for (final quiet in [..._quieters]) {
      bool closed;
      try {
        closed = await quiet();
      } catch (_) {
        closed = false;
      }
      if (!closed) {
        token.release();
        return null;
      }
    }
    return token;
  }

  void _release() {
    if (--_held == 0) notifyListeners();
  }
}

/// One recording or playback's hold on the [VoiceGate].
class VoiceToken {
  VoiceToken._(this._gate);

  final VoiceGate _gate;
  bool _released = false;

  /// Gives the sound back. Safe to call more than once.
  void release() {
    if (_released) return;
    _released = true;
    _gate._release();
  }
}

/// The one gate shared by chat and the live room.
final voiceGateProvider = Provider<VoiceGate>((ref) => VoiceGate());
