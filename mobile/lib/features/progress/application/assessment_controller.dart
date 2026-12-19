import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/chat/domain/chat_models.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_load_controller.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_models.dart';

/// A teacher's decision on one Surah, from choice to record.
class AssessmentState {
  const AssessmentState({
    this.outcome,
    this.isSending = false,
    this.failure,
    this.recorded,
  });

  /// The choice waiting for confirmation.
  final AssessmentOutcome? outcome;
  final bool isSending;

  /// Why the latest attempt failed. The choice stays.
  final ProgressFailure? failure;

  /// The server's record of the latest decision.
  final SurahAssessment? recorded;
}

/// Sends a confirmed decision once. Nothing is queued: after a failure the
/// teacher confirms again.
class AssessmentController extends StateNotifier<AssessmentState> {
  AssessmentController({
    required Future<SurahAssessment> Function(
            AssessmentOutcome outcome, String idempotencyKey)
        send,
    required void Function() refresh,
  })  : _send = send,
        _refresh = refresh,
        super(const AssessmentState());

  final Future<SurahAssessment> Function(AssessmentOutcome, String) _send;
  final void Function() _refresh;

  /// Keys of decisions whose result is unknown. A lost answer may hide a saved
  /// record, so the same choice keeps its key until the server answers.
  final _keys = <AssessmentOutcome, String>{};

  void choose(AssessmentOutcome outcome) =>
      state = AssessmentState(outcome: outcome);

  /// Returns to the choices.
  void cancel() => state = const AssessmentState();

  Future<void> confirm() async {
    final outcome = state.outcome;
    if (outcome == null || state.isSending) return;
    state = AssessmentState(outcome: outcome, isSending: true);
    try {
      final key = _keys.putIfAbsent(outcome, newChatIdempotencyKey);
      final recorded = await _send(outcome, key);
      if (!mounted) return;
      _keys.clear();
      state = AssessmentState(recorded: recorded);
      _refresh();
    } catch (error) {
      if (!mounted) return;
      final failure = progressFailureOf(error);
      state = AssessmentState(outcome: outcome, failure: failure);
      if (failure
          case ProgressFailure.conflict || ProgressFailure.unavailable) {
        _keys.remove(outcome);
        _refresh();
      }
    }
  }
}
