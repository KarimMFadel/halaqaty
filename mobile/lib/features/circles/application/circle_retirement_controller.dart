import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/identity/identity_provider.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';

enum CircleArchiveResult { archived, sessionActive, failed }

class CircleRetirementController {
  CircleRetirementController(this._ref);

  final Ref _ref;

  Future<CircleArchiveResult> archive(String circleId) async {
    try {
      final credentials = await _ref.read(circleCredentialsProvider)();
      await _ref.read(circleApiClientProvider).archiveCircle(
            firebaseIdToken: credentials.token,
            sessionId: credentials.sessionId,
            circleId: circleId,
          );
      _ref.invalidate(circleDetailProvider(circleId));
      _ref.invalidate(circleMembersProvider(circleId));
      return CircleArchiveResult.archived;
    } on DioException catch (error) {
      if (error.response?.statusCode == 401) {
        await _ref.read(circleSessionLogoutProvider)();
      }
      return _errorCode(error) == 'ERR_CIRCLE_SESSION_ACTIVE'
          ? CircleArchiveResult.sessionActive
          : CircleArchiveResult.failed;
    } on IdentityFailure {
      return CircleArchiveResult.failed;
    } on StateError {
      return CircleArchiveResult.failed;
    }
  }

  static Object? _errorCode(DioException error) {
    final body = error.response?.data;
    final envelope = body is Map ? body['error'] : null;
    return envelope is Map ? envelope['code'] : null;
  }
}

final circleRetirementControllerProvider = Provider(
  CircleRetirementController.new,
);
