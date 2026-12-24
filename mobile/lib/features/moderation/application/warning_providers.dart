import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/moderation/application/moderation_failure.dart';
import 'package:halaqaty_mobile/features/moderation/data/moderation_api_client.dart';
import 'package:halaqaty_mobile/features/moderation/domain/moderation_models.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_load_controller.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';

/// The signed-in person's warnings that still count, newest first.
final myWarningsProvider = StateNotifierProvider.autoDispose<
    ProgressLoadController<List<AccountWarning>>,
    ProgressLoadState<List<AccountWarning>>>((ref) {
  final request = ref.watch(signedInRequestProvider);
  final api = ref.watch(moderationApiClientProvider);
  return ProgressLoadController((_) => request((credentials) async => (
        content: await api.myWarnings(credentials),
        nextCursor: null,
      )));
});

/// The warning being confirmed, or why the last attempt failed.
class AcknowledgementState {
  const AcknowledgementState(
      {this.warningId, this.isSending = false, this.failure});

  final String? warningId;
  final bool isSending;
  final ModerationFailure? failure;
}

class AcknowledgementController extends StateNotifier<AcknowledgementState> {
  AcknowledgementController(this._ref) : super(const AcknowledgementState());

  final Ref _ref;

  Future<void> acknowledge(String warningId) async {
    if (state.isSending) return;
    state = AcknowledgementState(warningId: warningId, isSending: true);
    ModerationFailure? failure;
    try {
      await _ref.read(signedInRequestProvider)((credentials) => _ref
          .read(moderationApiClientProvider)
          .acknowledgeWarning(credentials, warningId));
    } catch (error) {
      failure = moderationFailureOf(error);
    }
    if (!mounted) return;
    // A missing warning was withdrawn or stopped counting: the list tells.
    if (failure == null || failure == ModerationFailure.missing) {
      await _ref.read(myWarningsProvider.notifier).reload();
      failure = null;
    }
    if (mounted) {
      state = AcknowledgementState(warningId: warningId, failure: failure);
    }
  }
}

final acknowledgementProvider = StateNotifierProvider.autoDispose<
    AcknowledgementController, AcknowledgementState>((ref) {
  ref.watch(signedInRequestProvider);
  return AcknowledgementController(ref);
});
