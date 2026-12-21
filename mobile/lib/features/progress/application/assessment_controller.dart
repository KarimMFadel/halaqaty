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
    required void Function(bool isUnanswered) onUnansweredChanged,
  })  : _send = send,
        _refresh = refresh,
        _onUnansweredChanged = onUnansweredChanged,
        super(const AssessmentState());

  final Future<SurahAssessment> Function(AssessmentOutcome, String) _send;
  final void Function() _refresh;

  final void Function(bool isUnanswered) _onUnansweredChanged;

  /// The latest decision sent without an answer. It may be saved, so sending it
  /// again reuses its key. A different decision replaces it: the old key would
  /// then return a record that is no longer the latest.
  ({AssessmentOutcome outcome, String key})? _unanswered;

  void choose(AssessmentOutcome outcome) =>
      state = AssessmentState(outcome: outcome);

  /// Returns to the choices.
  void cancel() => state = const AssessmentState();

  Future<void> confirm() async {
    final outcome = state.outcome;
    if (outcome == null || state.isSending) return;
    final previous = _unanswered;
    final decision = previous?.outcome == outcome
        ? previous!
        : (outcome: outcome, key: newChatIdempotencyKey());
    _unanswered = decision;
    _onUnansweredChanged(true);
    state = AssessmentState(outcome: outcome, isSending: true);
    try {
      final recorded = await _send(outcome, decision.key);
      if (!mounted) return;
      state = AssessmentState(recorded: recorded);
      _finish();
    } catch (error) {
      if (!mounted) return;
      final failure = progressFailureOf(error);
      state = AssessmentState(outcome: outcome, failure: failure);
      if (failure
          case ProgressFailure.conflict || ProgressFailure.unavailable) {
        _finish();
      }
    }
  }

  void _finish() {
    _unanswered = null;
    _refresh();
    _onUnansweredChanged(false);
  }
}
