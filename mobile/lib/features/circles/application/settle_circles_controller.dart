import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/profile/application/account_closure_controller.dart';

/// What the owner chose to happen to a circle.
enum CircleOutcome { handOver, archive }

/// The owner's unsent choices for one circle, and the last failed request.
class CircleChoice {
  const CircleChoice({
    this.outcome,
    this.newOwnerId,
    this.isBusy = false,
    this.problem,
  });

  final CircleOutcome? outcome;
  final String? newOwnerId;
  final bool isBusy;
  final ClosureProblem? problem;
}

/// Choices by circle ID. They last only while the closure screens are open
/// and archive nothing: the closing request does that.
class SettleCirclesController extends StateNotifier<Map<String, CircleChoice>> {
  SettleCirclesController(this._ref) : super(const {});

  final Ref _ref;

  void choose(String circleId, CircleOutcome outcome) {
    // Someone may have joined, left, or changed role since the last look.
    if (outcome == CircleOutcome.handOver) {
      _ref.invalidate(circleMembersProvider(circleId));
    }
    _set(circleId, CircleChoice(outcome: outcome));
  }

  void chooseNewOwner(String circleId, String userId) => _set(circleId,
      CircleChoice(outcome: CircleOutcome.handOver, newOwnerId: userId));

  Future<void> sendRequest(String circleId) async {
    final newOwnerId = state[circleId]?.newOwnerId;
    if (newOwnerId == null) return;
    await _change(
      circleId,
      (api, credentials) => api.createOwnershipTransfer(
        firebaseIdToken: credentials.token,
        sessionId: credentials.sessionId,
        circleId: circleId,
        recipientUserId: newOwnerId,
      ),
    );
  }

  Future<void> cancelRequest(String circleId) => _change(
        circleId,
        (api, credentials) => api.cancelOwnershipTransfer(
          firebaseIdToken: credentials.token,
          sessionId: credentials.sessionId,
          circleId: circleId,
        ),
      );

  Future<void> _change(
    String circleId,
    Future<void> Function(CircleApiClient, CircleCredentials) request,
  ) async {
    final choice = state[circleId] ?? const CircleChoice();
    if (choice.isBusy) return;
    _set(
        circleId,
        CircleChoice(
          outcome: choice.outcome,
          newOwnerId: choice.newOwnerId,
          isBusy: true,
        ));
    ClosureProblem? problem;
    try {
      final credentials = await _ref.read(circleCredentialsProvider.future);
      await request(_ref.read(circleApiClientProvider), credentials);
    } catch (error) {
      problem = transferProblem(error);
      if (error is DioException && error.response?.statusCode == 401) {
        await _ref.read(circleSessionLogoutProvider)();
      }
    }
    if (!mounted) return;
    // The server's list decides what the card shows next, after a refusal too.
    _ref.invalidate(circleMembersProvider(circleId));
    _ref.invalidate(accountClosureStatusProvider);
    try {
      await _ref.read(accountClosureStatusProvider.future);
    } catch (_) {
      // The screen shows this failure itself, with Retry.
    }
    if (!mounted) return;
    _set(
        circleId,
        problem == null
            ? const CircleChoice()
            : CircleChoice(outcome: choice.outcome, problem: problem));
  }

  void _set(String circleId, CircleChoice choice) =>
      state = {...state, circleId: choice};
}

/// Why a request about ownership failed.
ClosureProblem transferProblem(Object error) {
  if (error is! DioException || error.response != null) {
    return ClosureProblem.notCompleted;
  }
  return switch (error.type) {
    DioExceptionType.connectionError ||
    DioExceptionType.connectionTimeout =>
      ClosureProblem.offline,
    _ => ClosureProblem.unknownOutcome,
  };
}

final settleCirclesProvider = StateNotifierProvider.autoDispose<
    SettleCirclesController, Map<String, CircleChoice>>(
  SettleCirclesController.new,
);
