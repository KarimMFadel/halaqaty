import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';
import 'package:halaqaty_mobile/features/notifications/application/notification_history_controller.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_presence.dart';

/// How long working requests wait before one asks again for an account that
/// could not be read, so that a failing server is not asked at every request.
const _pauseAfterAttempt = Duration(seconds: 30);

/// Reads the signed-in account again after a start that could not, such as one
/// without internet: when the app comes back on screen, or when any request
/// works. Nothing is asked while the account is known or nothing happens.
///
/// While a room screen is open it waits until the room closes: a new user
/// rebuilds the room, which would end the call or lose the result of a session
/// that just ended.
final missingUserLoaderProvider = Provider<void>((ref) {
  final dio = ref.watch(dioProvider);
  Timer? pause;

  void load() {
    final auth = ref.read(authControllerProvider);
    final isRoomOpen = ref.read(isRoomScreenOpenProvider);
    if (!auth.isAuthenticated || auth.user != null || isRoomOpen()) return;
    pause?.cancel();
    pause = Timer(_pauseAfterAttempt, () {});
    unawaited(ref
        .read(authControllerProvider.notifier)
        .loadMissingUser(canApply: () => !isRoomOpen()));
  }

  final onWorkingRequest = InterceptorsWrapper(onResponse: (response, handler) {
    handler.next(response);
    if (!(pause?.isActive ?? false)) load();
  });
  dio.interceptors.add(onWorkingRequest);
  final onResume = ref.watch(appLifecycleStreamProvider).listen((state) {
    if (state == AppLifecycleState.resumed) load();
  });
  final onRoomClosed =
      ref.watch(roomScreenClosedProvider).listen((_) => load());
  ref.onDispose(() {
    pause?.cancel();
    dio.interceptors.remove(onWorkingRequest);
    unawaited(onResume.cancel());
    unawaited(onRoomClosed.cancel());
  });
});
