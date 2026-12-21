import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_discovery_controller.dart';
import 'package:halaqaty_mobile/features/circles/application/settle_circles_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/profile/application/account_closure_controller.dart';

/// A request and my role in its circle, or null when it can no longer be
/// answered.
final ownershipRequestProvider = FutureProvider.autoDispose
    .family<({OwnershipTransfer transfer, bool isTeacher})?, String>(
        (ref, transferId) async {
  final transfers = await ref.watch(myOwnershipTransfersProvider.future);
  final transfer = transfers.where((t) => t.id == transferId).firstOrNull;
  if (transfer == null) return null;
  final myId = ref.watch(authControllerProvider.select((a) => a.user?.id));
  // Loaded again: the screen promises what happens to my role, and it may have
  // changed since another screen read the members.
  final members =
      await ref.refresh(circleMembersProvider(transfer.circleId).future);
  return (
    transfer: transfer,
    isTeacher:
        members.any((m) => m.userId == myId && m.role == CircleRole.teacher),
  );
});

enum OwnershipAnswer { accepted, declined, gone }

class OwnershipAnswerState {
  const OwnershipAnswerState({
    this.submitting,
    this.answer,
    this.transfer,
    this.problem,
  });

  /// The answer being sent.
  final OwnershipAnswer? submitting;
  final OwnershipAnswer? answer;

  /// What was answered. It has left the list by then.
  final OwnershipTransfer? transfer;
  final ClosureProblem? problem;
}

class OwnershipAnswerController extends StateNotifier<OwnershipAnswerState> {
  OwnershipAnswerController(this._ref) : super(const OwnershipAnswerState());

  final Ref _ref;

  Future<void> send(OwnershipTransfer transfer, {required bool accepts}) async {
    if (state.submitting != null) return;
    final answer =
        accepts ? OwnershipAnswer.accepted : OwnershipAnswer.declined;
    state = OwnershipAnswerState(submitting: answer);
    try {
      final credentials = await _ref.read(circleCredentialsProvider.future);
      await _ref.read(circleApiClientProvider).answerOwnershipTransfer(
            firebaseIdToken: credentials.token,
            sessionId: credentials.sessionId,
            transferId: transfer.id,
            accepts: accepts,
          );
      _finish(OwnershipAnswerState(answer: answer, transfer: transfer));
    } catch (error) {
      final status = error is DioException ? error.response?.statusCode : null;
      if (status == 401 && mounted) {
        await _ref.read(circleSessionLogoutProvider)();
      }
      _finish(status == 404 || status == 409
          ? OwnershipAnswerState(
              answer: OwnershipAnswer.gone, transfer: transfer)
          : OwnershipAnswerState(problem: transferProblem(error)));
    }
  }

  void _finish(OwnershipAnswerState next) {
    if (!mounted) return;
    state = next;
    final transfer = next.transfer;
    if (transfer == null) return;
    _ref.invalidate(myOwnershipTransfersProvider);
    _ref.invalidate(circleDetailProvider(transfer.circleId));
    _ref.invalidate(circleMembersProvider(transfer.circleId));
    if (next.answer == OwnershipAnswer.accepted) {
      _ref.read(circleDiscoveryControllerProvider.notifier).loadMyCircles();
    }
  }
}

final ownershipAnswerProvider = StateNotifierProvider.autoDispose
    .family<OwnershipAnswerController, OwnershipAnswerState, String>(
  (ref, transferId) => OwnershipAnswerController(ref),
);
