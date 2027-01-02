import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/identity/identity_provider.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_discovery_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';

enum CircleLeaveResult { left, owner, lastTeacher, failed }

/// Leaves a circle as the signed-in member (OQ-067).
class CircleLeaveController {
  CircleLeaveController(this._ref);

  final Ref _ref;

  Future<CircleLeaveResult> leave(String circleId) async {
    try {
      final credentials = await _ref.read(circleCredentialsProvider)();
      await _ref.read(circleApiClientProvider).leaveCircle(
            firebaseIdToken: credentials.token,
            sessionId: credentials.sessionId,
            circleId: circleId,
          );
      // The circle list only needs updating when a screen has loaded it.
      if (_ref.exists(circleDiscoveryControllerProvider)) {
        _ref
            .read(circleDiscoveryControllerProvider.notifier)
            .forgetCircle(circleId);
      }
      return CircleLeaveResult.left;
    } on DioException catch (error) {
      if (error.response?.statusCode == 401) {
        await _ref.read(circleSessionLogoutProvider)();
      }
      final body = error.response?.data;
      final envelope = body is Map ? body['error'] : null;
      final code = envelope is Map ? envelope['code'] : null;
      return switch (code) {
        'ERR_CIRCLE_OWNER_LEAVE' => CircleLeaveResult.owner,
        'ERR_CIRCLE_LAST_TEACHER' => CircleLeaveResult.lastTeacher,
        _ => CircleLeaveResult.failed,
      };
    } on IdentityFailure {
      return CircleLeaveResult.failed;
    } on StateError {
      return CircleLeaveResult.failed;
    }
  }
}

final circleLeaveControllerProvider = Provider(CircleLeaveController.new);
