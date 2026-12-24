import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/audio/voice_gate.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_media_access_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/voice_note_controller.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_media_api.dart';
import 'package:halaqaty_mobile/features/moderation/application/moderation_failure.dart';
import 'package:halaqaty_mobile/features/moderation/data/moderation_api_client.dart';
import 'package:halaqaty_mobile/features/moderation/domain/moderation_models.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_load_controller.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';
import 'package:halaqaty_mobile/features/progress/data/progress_api_client.dart';

final reportTabProvider = StateProvider.autoDispose<ReportListStatus>((ref) {
  ref.watch(signedInRequestProvider);
  return ReportListStatus.open;
});

final staffReportsProvider = StateNotifierProvider.autoDispose.family<
    ProgressLoadController<List<ReportSummary>>,
    ProgressLoadState<List<ReportSummary>>,
    ReportListStatus>((ref, status) {
  final request = ref.watch(signedInRequestProvider);
  final api = ref.watch(moderationApiClientProvider);
  return ProgressLoadController((cursor) => request((credentials) =>
      api.reports(credentials, status: status, cursor: cursor)));
});

final staffReportProvider = StateNotifierProvider.autoDispose.family<
    ProgressLoadController<StaffReport>,
    ProgressLoadState<StaffReport>,
    String>((ref, reportId) {
  final request = ref.watch(signedInRequestProvider);
  final api = ref.watch(moderationApiClientProvider);
  return ProgressLoadController((_) => request((credentials) async => (
        content: await api.report(credentials, reportId),
        nextCursor: null,
      )));
});

/// What app staff typed and what came of sending it.
class ReportDecisionState {
  const ReportDecisionState({
    this.reason,
    this.explanation = '',
    this.removesMessage = false,
    this.isIncomplete = false,
    this.isSending = false,
    this.failure,
  });

  final ModerationReason? reason;
  final String explanation;
  final bool removesMessage;

  /// The person tried to send without a reason or a long enough explanation.
  final bool isIncomplete;
  final bool isSending;
  final ModerationFailure? failure;

  bool get isValid =>
      reason != null &&
      isWithinLength(explanation, explanationMinLength, explanationMaxLength);

  /// The same text, without the previous attempt's result unless given.
  ReportDecisionState _with({
    ModerationReason? reason,
    String? explanation,
    bool? removesMessage,
    bool isIncomplete = false,
    bool isSending = false,
    ModerationFailure? failure,
  }) =>
      ReportDecisionState(
        reason: reason ?? this.reason,
        explanation: explanation ?? this.explanation,
        removesMessage: removesMessage ?? this.removesMessage,
        isIncomplete: isIncomplete,
        isSending: isSending,
        failure: failure,
      );
}

/// Decides one report and reverses the person's earlier actions. Each method
/// returns whether the server accepted it.
class ReportDecisionController extends StateNotifier<ReportDecisionState> {
  ReportDecisionController(this._ref, this._reportId)
      : super(const ReportDecisionState());

  final Ref _ref;
  final String _reportId;

  void chooseReason(ModerationReason reason) =>
      state = state._with(reason: reason);

  void writeExplanation(String text) =>
      state = state._with(explanation: text, isIncomplete: state.isIncomplete);

  void setRemovesMessage(bool removes) =>
      state = state._with(removesMessage: removes);

  /// Forgets the result of an earlier attempt, before a new form opens.
  void clearFailure() {
    if (!state.isSending) state = state._with();
  }

  /// Whether the form can be sent. Says what is missing when it cannot.
  bool validate() {
    state = state._with(isIncomplete: !state.isValid);
    return state.isValid;
  }

  Future<bool> dismiss() => _send((api, credentials) async =>
      _showReport(await api.dismiss(credentials, _reportId)));

  Future<bool> removeMessage() => _send((api, credentials) async =>
      _showReport(await api.removeMessage(credentials, _reportId)));

  Future<bool> confirmBreach(BreachDecision decision) async {
    if (!validate()) return false;
    final breach = ConfirmedBreach(
      decision: decision,
      reason: state.reason!,
      explanation: state.explanation,
      removesMessage: state.removesMessage,
    );
    return _send((api, credentials) async =>
        _showReport(await api.confirmBreach(credentials, _reportId, breach)));
  }

  Future<bool> reverse(String actionId, String note) =>
      _send((api, credentials) async {
        await api.reverse(credentials, actionId, note: note);
        if (mounted) await _reloadReport();
      });

  Future<bool> _send(
      Future<void> Function(ModerationApiClient, ProgressCredentials)
          write) async {
    if (state.isSending) return false;
    state = state._with(isSending: true);
    try {
      await _ref.read(signedInRequestProvider)((credentials) =>
          write(_ref.read(moderationApiClientProvider), credentials));
      if (mounted) state = state._with();
      return true;
    } catch (error) {
      if (!mounted) return false;
      final failure = moderationFailureOf(error);
      if (failure.isReportOutdated) await _reloadReport();
      if (mounted) state = state._with(failure: failure);
      return false;
    }
  }

  void _showReport(StaffReport report) {
    if (!mounted) return;
    _ref.read(staffReportProvider(_reportId).notifier).replace(report);
  }

  Future<void> _reloadReport() =>
      _ref.read(staffReportProvider(_reportId).notifier).reload();
}

final reportDecisionProvider = StateNotifierProvider.autoDispose
    .family<ReportDecisionController, ReportDecisionState, String>(
        (ref, reportId) {
  ref.watch(signedInRequestProvider);
  return ReportDecisionController(ref, reportId);
});

/// Plays or saves the reported voice message or file. The link in the report
/// expires, so each opening reads the report again.
final reportMediaProvider = StateNotifierProvider.autoDispose
    .family<ChatMediaAccessController, ChatMediaAccessState, String>(
        (ref, reportId) {
  final request = ref.watch(signedInRequestProvider);
  final api = ref.watch(moderationApiClientProvider);
  return ChatMediaAccessController(
    player: JustAudioPreviewPlayer(),
    gate: ref.watch(voiceGateProvider),
    renew: () async {
      final report =
          await request((credentials) => api.report(credentials, reportId));
      final url = report.message?.mediaUrl;
      if (url == null) throw StateError('The reported file is gone.');
      // Used at once and never shown, so its expiry does not matter here.
      return ChatMediaAccess(url: url, expiresAt: DateTime.now());
    },
    download: downloadChatPdf,
  );
});
