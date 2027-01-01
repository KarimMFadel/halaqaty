import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';

/// How long Home waits for the remembered side.
const _patience = Duration(seconds: 2);

enum HomeSide { learning, circles }

/// The side of Home that a person with both roles chose last on this device,
/// or null until it has been read, so that the other side never shows first.
/// It is kept after signing out, since it says nothing private.
class HomeSideController extends StateNotifier<HomeSide?> {
  HomeSideController(this._storage, {required String? userId})
      : _userId = userId,
        super(userId == null ? HomeSide.circles : null) {
    if (userId == null) return;
    _waiting = Timer(_patience, () => state ??= HomeSide.circles);
    unawaited(_restore());
  }

  final FlutterSecureStorage _storage;
  final String? _userId;
  Timer? _waiting;

  String get _key => 'halaqaty_home_side_$_userId';

  void choose(HomeSide side) {
    state = side;
    unawaited(_remember(side));
  }

  Future<void> _restore() async {
    HomeSide? side;
    try {
      side = HomeSide.values.asNameMap()[await _storage.read(key: _key)];
    } catch (_) {
      // Without the remembered value the first side shows.
    }
    _waiting?.cancel();
    // An answer after the wait must not move the page under a finger.
    if (mounted && state == null) state = side ?? HomeSide.circles;
  }

  @override
  void dispose() {
    _waiting?.cancel();
    super.dispose();
  }

  Future<void> _remember(HomeSide side) async {
    if (_userId == null) return;
    try {
      await _storage.write(key: _key, value: side.name);
    } catch (_) {
      // Only the side of the next start depends on it.
    }
  }
}

final homeSideProvider =
    StateNotifierProvider<HomeSideController, HomeSide?>((ref) {
  final userId =
      ref.watch(authControllerProvider.select((auth) => auth.user?.id));
  return HomeSideController(ref.watch(flutterSecureStorageProvider),
      userId: userId);
});
