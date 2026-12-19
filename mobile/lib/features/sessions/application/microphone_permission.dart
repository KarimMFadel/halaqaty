import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const _channel = MethodChannel('halaqaty/microphone_permission');

/// Device answer to a microphone request.
enum MicrophoneAccess {
  granted,
  denied,

  /// The system will not ask again; only its settings can change the answer.
  permanentlyDenied,
}

/// Microphone permission through the app's own Kotlin and Swift channel.
class MicrophonePermission {
  const MicrophonePermission();

  static bool get _isSupported =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  /// Asks the person when the system still allows asking, then reports the
  /// answer. Call only after they tap to open their microphone.
  Future<MicrophoneAccess> request() async {
    // Desktop test hosts have no channel; their media layer asks by itself.
    if (!_isSupported) return MicrophoneAccess.granted;
    final access = await _channel.invokeMethod<String>('request');
    return MicrophoneAccess.values.byName(access!);
  }

  /// Opens this app's page in the device settings.
  Future<void> openSettings() => _channel.invokeMethod<void>('openSettings');
}

final microphonePermissionProvider =
    Provider<MicrophonePermission>((ref) => const MicrophonePermission());
