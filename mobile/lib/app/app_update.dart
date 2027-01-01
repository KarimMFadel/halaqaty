import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_presence.dart';

/// The build number of this release: the number after "+" in `pubspec.yaml`.
/// Change both together.
const currentAppBuild = 1;

/// The oldest app build that still works with the server, named on every
/// answer. Zero stops no app.
const minAppBuildHeader = 'X-Halaqaty-Min-App-Build';

/// What asking the server again about this version found.
enum AppVersionCheck { accepted, outdated, noConnection }

/// Whether the server says that this version of the app is too old to go on.
final appOutdatedProvider =
    NotifierProvider<AppOutdatedNotifier, bool>(AppOutdatedNotifier.new);

/// Reads the oldest working build from the server's answers. An answer without
/// it, such as one of a Wi-Fi sign-in page, changes nothing.
///
/// While a room screen is open the news waits until the room closes, because
/// the update page would end the call.
class AppOutdatedNotifier extends Notifier<bool> {
  bool _isOutdated = false;

  @override
  bool build() {
    final dio = ref.watch(dioProvider);
    final onAnswer = InterceptorsWrapper(
      onResponse: (response, handler) {
        _read(response);
        handler.next(response);
      },
      onError: (error, handler) {
        _read(error.response);
        handler.next(error);
      },
    );
    // First, before the server's timeout answer becomes a lost one.
    dio.interceptors.insert(0, onAnswer);
    final onRoomClosed =
        ref.watch(roomScreenClosedProvider).listen((_) => _apply());
    ref.onDispose(() {
      dio.interceptors.remove(onAnswer);
      unawaited(onRoomClosed.cancel());
    });
    return _isOutdated;
  }

  /// Asks the server again. The health address needs no account, so this works
  /// signed out as well.
  Future<AppVersionCheck> checkAgain() async {
    final dio = ref.read(dioProvider);
    try {
      final answer = await dio.getUri<Object?>(
        Uri.parse(dio.options.baseUrl).resolve('/health'),
        options: Options(validateStatus: (_) => true),
      );
      if (_minBuild(answer) == null) return AppVersionCheck.noConnection;
    } on DioException {
      return AppVersionCheck.noConnection;
    }
    return _isOutdated ? AppVersionCheck.outdated : AppVersionCheck.accepted;
  }

  void _read(Response<Object?>? answer) {
    final minBuild = _minBuild(answer);
    if (minBuild == null) return;
    _isOutdated = currentAppBuild < minBuild;
    _apply();
  }

  void _apply() {
    if (!ref.read(isRoomScreenOpenProvider)()) state = _isOutdated;
  }

  static int? _minBuild(Response<Object?>? answer) =>
      int.tryParse(answer?.headers[minAppBuildHeader]?.firstOrNull ?? '');
}
