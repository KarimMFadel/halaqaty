import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/identity/identity_provider.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';

class EditCircleState {
  const EditCircleState({
    this.isSaving = false,
    this.failed = false,
    this.fieldErrors = const {},
  });

  final bool isSaving;
  final bool failed;
  final Map<String, String> fieldErrors;
}

/// Saves a teacher's changes to a circle's details through `PUT /circles/{id}`.
class EditCircleController extends StateNotifier<EditCircleState> {
  EditCircleController(this._ref) : super(const EditCircleState());

  final Ref _ref;

  Future<bool> save(String circleId, UpdateCircleRequest request) async {
    state = const EditCircleState(isSaving: true);
    try {
      final credentials = await _ref.read(circleCredentialsProvider)();
      await _ref.read(circleApiClientProvider).updateCircle(
            firebaseIdToken: credentials.token,
            sessionId: credentials.sessionId,
            circleId: circleId,
            request: request,
          );
      _ref.invalidate(circleDetailProvider(circleId));
      if (mounted) state = const EditCircleState();
      return true;
    } on DioException catch (error) {
      if (error.response?.statusCode == 401) {
        await _ref.read(circleSessionLogoutProvider)();
      }
      if (mounted) {
        state = EditCircleState(failed: true, fieldErrors: _fieldErrors(error));
      }
      return false;
    } on IdentityFailure {
      if (mounted) state = const EditCircleState(failed: true);
      return false;
    } on StateError {
      if (mounted) state = const EditCircleState(failed: true);
      return false;
    }
  }

  static Map<String, String> _fieldErrors(DioException error) {
    final body = error.response?.data;
    final envelope = body is Map ? body['error'] : null;
    final fields = envelope is Map ? envelope['fields'] : null;
    return {
      if (fields is Map)
        for (final entry in fields.entries)
          if (entry.key is String && entry.value is String)
            entry.key as String: entry.value as String,
    };
  }
}

final editCircleControllerProvider =
    StateNotifierProvider.autoDispose<EditCircleController, EditCircleState>(
  EditCircleController.new,
);
