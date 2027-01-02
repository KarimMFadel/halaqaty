import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/identity/identity_provider.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_discovery_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';

enum CircleTakeoverResult { tookOver, unavailable, failed }

/// Takes over an archived circle whose owner is erased (F-001 T149, OQ-071).
/// The server checks every rule again; the first to accept wins.
class CircleTakeoverController {
  CircleTakeoverController(this._ref);

  final Ref _ref;

  Future<CircleTakeoverResult> takeOver(String circleId) async {
    final running = _ref.read(circleTakeoverRunningProvider(circleId).notifier);
    if (running.state) return CircleTakeoverResult.failed;
    running.state = true;
    try {
      return await _takeOver(circleId);
    } finally {
      running.state = false;
    }
  }

  Future<CircleTakeoverResult> _takeOver(String circleId) async {
    try {
      final credentials = await _ref.read(circleCredentialsProvider)();
      await _ref.read(circleApiClientProvider).takeOverCircle(
            firebaseIdToken: credentials.token,
            sessionId: credentials.sessionId,
            circleId: circleId,
          );
      _refresh(circleId);
      return CircleTakeoverResult.tookOver;
    } on DioException catch (error) {
      if (error.response?.statusCode == 401) {
        await _ref.read(circleSessionLogoutProvider)();
      }
      final body = error.response?.data;
      final envelope = body is Map ? body['error'] : null;
      final code = envelope is Map ? envelope['code'] : null;
      if (code == 'ERR_CIRCLE_TAKEOVER_UNAVAILABLE') {
        _refresh(circleId);
        return CircleTakeoverResult.unavailable;
      }
      return CircleTakeoverResult.failed;
    } on IdentityFailure {
      return CircleTakeoverResult.failed;
    } on StateError {
      return CircleTakeoverResult.failed;
    }
  }

  void _refresh(String circleId) {
    _ref.invalidate(circleDetailProvider(circleId));
    _ref.invalidate(circleMembersProvider(circleId));
    _ref.invalidate(myCirclesRefreshProvider);
  }
}

/// True while a takeover of this circle is on its way, so the button cannot
/// send a second one.
final circleTakeoverRunningProvider =
    StateProvider.autoDispose.family<bool, String>((_, __) => false);

final circleTakeoverControllerProvider = Provider(CircleTakeoverController.new);
