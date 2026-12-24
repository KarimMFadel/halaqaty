import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/app/app_locale_controller.dart';
import 'package:halaqaty_mobile/core/audio/live_room_words.dart';

/// Where the person stands in a live session, as its notification says it.
enum LiveRoomStanding {
  reconnecting,
  disconnected,
  askedByTeacher,
  askedBySupervisor,
  reciting,
  chosen,
  next,
  muted,

  /// A call or another app took the audio.
  audioTaken,
  listening,
}

/// What a press on the notification asks for: only the session page, or the
/// microphone too.
enum LiveRoomCommand { show, open, close }

/// One press, for one session only.
typedef LiveRoomPress = ({LiveRoomCommand command, String sessionId});

/// What the lasting notification of a live session says. It names no circle
/// and no person (F-020 FR-017a).
@immutable
class LiveRoomNotice {
  const LiveRoomNotice({
    required this.sessionId,
    required this.standing,
    required this.microphoneOpen,
    this.voiceMessage = false,
    this.button,
  });

  final String sessionId;
  final LiveRoomStanding standing;
  final bool microphoneOpen;

  /// Whether a voice message holds the sound.
  final bool voiceMessage;

  /// The one button, or null when the microphone cannot change now.
  final LiveRoomCommand? button;

  @override
  bool operator ==(Object other) =>
      other is LiveRoomNotice &&
      other.sessionId == sessionId &&
      other.standing == standing &&
      other.microphoneOpen == microphoneOpen &&
      other.voiceMessage == voiceMessage &&
      other.button == button;

  @override
  int get hashCode =>
      Object.hash(sessionId, standing, microphoneOpen, voiceMessage, button);
}

/// Keeps a live session heard, and an open microphone open, while the phone
/// is locked or another app is on screen (F-020 FR-017a).
abstract interface class LiveRoomService {
  /// Shows the lasting notification of a live session. Returns whether the
  /// phone keeps the session, and the microphone when it is open, once the app
  /// is hidden. Blocked notifications hide it, and the session is kept all the
  /// same. Call it only while the app is on screen.
  Future<bool> show(LiveRoomNotice notice);

  /// Changes only what the notification says, also while the phone is locked.
  /// The microphone must be as the last [show] said.
  Future<void> update(LiveRoomNotice notice);

  /// Removes the notification and gives up the background right at once.
  Future<void> stop();

  /// Presses on the notification, once the app is on screen and the phone is
  /// unlocked.
  Stream<LiveRoomPress> get presses;
}

/// [LiveRoomService] over the channels in `MainActivity.kt`. A phone without
/// them, such as an iPhone, keeps nothing once the app is hidden.
class PlatformLiveRoomService implements LiveRoomService {
  PlatformLiveRoomService({required bool Function() isArabic})
      : _isArabic = isArabic;

  static const _methods = MethodChannel('halaqaty/live_room_service');
  static const _presses = EventChannel('halaqaty/live_room_presses');

  final bool Function() _isArabic;

  /// What is shown now, to say it again in another language.
  LiveRoomNotice? _shown;

  @override
  Future<bool> show(LiveRoomNotice notice) async {
    _shown = notice;
    return await _invoke<bool>('show', _words(notice)) ?? false;
  }

  @override
  Future<void> update(LiveRoomNotice notice) async {
    if (_shown == null) return;
    _shown = notice;
    await _invoke<void>('update', _words(notice));
  }

  /// Says the same in the language the person has just chosen.
  Future<void> languageChanged() async {
    if (_shown case final shown?) await update(shown);
  }

  @override
  Future<void> stop() async {
    _shown = null;
    await _invoke<void>('stop');
  }

  @override
  Stream<LiveRoomPress> get presses => _presses
      .receiveBroadcastStream()
      .handleError(
        (Object error) => debugPrint('Live room presses: $error'),
        test: (error) =>
            error is MissingPluginException || error is PlatformException,
      )
      .map(_press)
      .where((press) => press != null)
      .cast<LiveRoomPress>();

  static LiveRoomPress? _press(Object? event) {
    if (event is! Map) return null;
    final command = LiveRoomCommand.values.asNameMap()[event['command']];
    final sessionId = event['sessionId'];
    return command == null || sessionId is! String
        ? null
        : (command: command, sessionId: sessionId);
  }

  Map<String, Object?> _words(LiveRoomNotice notice) {
    final arabic = _isArabic();
    final button = notice.button;
    return {
      'sessionId': notice.sessionId,
      'microphoneOpen': notice.microphoneOpen,
      'channelName': LiveRoomWords.channel(arabic),
      'title': LiveRoomWords.title(notice, arabic),
      'text': LiveRoomWords.text(notice, arabic),
      'button': button?.name,
      'buttonLabel':
          button == null ? null : LiveRoomWords.button(button, arabic),
    };
  }

  static Future<T?> _invoke<T>(String method, [Object? arguments]) async {
    try {
      return await _methods.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (error) {
      debugPrint('Live room service: ${error.code}');
      return null;
    }
  }
}

final liveRoomServiceProvider = Provider<LiveRoomService>((ref) {
  final service = PlatformLiveRoomService(
      isArabic: () =>
          ref.read(appLocaleControllerProvider).languageCode == 'ar');
  ref.listen(appLocaleControllerProvider,
      (_, __) => unawaited(service.languageChanged()));
  return service;
});
