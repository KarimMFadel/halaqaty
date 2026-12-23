import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/app/app_locale_controller.dart';

/// Keeps a live session heard, and an open microphone open, while the phone
/// is locked or another app is on screen (F-020 FR-017a).
abstract interface class LiveRoomService {
  /// Shows the lasting notification of a live session. Returns whether the
  /// phone keeps the session, and the microphone when [microphoneOpen], once
  /// the app is hidden. Blocked notifications hide it, and the session is kept
  /// all the same. Call it only while the app is on screen.
  Future<bool> show({required bool microphoneOpen});

  /// Removes the notification and gives up the background right at once.
  Future<void> stop();

  /// One event each time the person closes the microphone from the
  /// notification.
  Stream<void> get muteRequests;
}

/// [LiveRoomService] over the channels in `MainActivity.kt`. A phone without
/// them, such as an iPhone, keeps nothing once the app is hidden.
class PlatformLiveRoomService implements LiveRoomService {
  const PlatformLiveRoomService({required bool Function() isArabic})
      : _isArabic = isArabic;

  static const _methods = MethodChannel('halaqaty/live_room_service');
  static const _mutes = EventChannel('halaqaty/live_room_mute');

  final bool Function() _isArabic;

  @override
  Future<bool> show({required bool microphoneOpen}) async {
    final ar = _isArabic();
    try {
      return await _methods.invokeMethod<bool>('show', {
            'microphoneOpen': microphoneOpen,
            'channelName': ar ? 'الجلسة المباشرة' : 'Live session',
            'title': microphoneOpen
                ? (ar ? 'ميكروفونك مفتوح' : 'Your microphone is open')
                : (ar ? 'أنت في الجلسة' : 'You are in the session'),
            'text': microphoneOpen
                ? (ar
                    ? 'المشاركون في الجلسة يسمعونك.'
                    : 'People in the session can hear you.')
                : (ar
                    ? 'ميكروفونك مغلق، والاستماع مستمر.'
                    : 'Your microphone is off. You can still listen.'),
            'muteLabel': ar ? 'إغلاق الميكروفون' : 'Turn off microphone',
          }) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (error) {
      debugPrint('Live room service: ${error.code}');
      return false;
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _methods.invokeMethod<void>('stop');
    } on MissingPluginException {
      // Nothing was shown.
    } on PlatformException catch (error) {
      debugPrint('Live room service: ${error.code}');
    }
  }

  @override
  Stream<void> get muteRequests => _mutes.receiveBroadcastStream().handleError(
        (Object error) => debugPrint('Live room mute: $error'),
        test: (error) =>
            error is MissingPluginException || error is PlatformException,
      );
}

final liveRoomServiceProvider = Provider<LiveRoomService>((ref) =>
    PlatformLiveRoomService(
        isArabic: () =>
            ref.read(appLocaleControllerProvider).languageCode == 'ar'));
