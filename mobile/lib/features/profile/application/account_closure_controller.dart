import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/profile/data/profile_api_client.dart';

/// Why a closure did not finish. Every value except [unknownOutcome] means
/// that nothing changed.
enum ClosureProblem {
  passwordMissing,
  wrongPassword,
  signInTooOld,
  nameAnswerMissing,
  inLiveSession,
  circleInSession,
  circlesChanged,
  unavailable,
  offline,
  notCompleted,
  unknownOutcome;

  bool get isAboutPassword =>
      this == passwordMissing || this == wrongPassword || this == signInTooOld;
}

/// The account this device just closed. [isCertain] is false when the
/// connection was lost and the server then refused the old session.
class ClosedAccount {
  const ClosedAccount(this.kind, {this.eraseAfter, this.isCertain = true});

  final AccountClosureKind kind;
  final DateTime? eraseAfter;
  final bool isCertain;
}

/// Set from the moment an account closes until the person leaves the result
/// screen. It outlives the session, so the router can show that screen.
final closedAccountProvider = StateProvider<ClosedAccount?>((ref) => null);

/// A closure whose answer has not arrived or was lost. If its session ends, the
/// account may be closed, and the person must be told (see `MyApp`).
final unansweredClosureProvider =
    StateProvider<({AccountClosureKind kind, String sessionId})?>(
        (ref) => null);

final accountClosureStatusProvider =
    FutureProvider.autoDispose<AccountClosureStatus>((ref) async {
  final sessionId = ref.read(authControllerProvider).sessionId;
  final token = await ref.read(firebaseAuthProvider).currentUser?.getIdToken();
  if (sessionId == null || token == null) {
    throw StateError('closure status needs a signed-in account');
  }
  try {
    return await ref
        .read(profileApiClientProvider)
        .closureStatus(firebaseIdToken: token, sessionId: sessionId);
  } on DioException catch (error) {
    if (error.response?.statusCode == 401) {
      await ref.read(authControllerProvider.notifier).logout();
    }
    rethrow;
  }
});

class AccountClosureState {
  const AccountClosureState({
    this.isSubmitting = false,
    this.keepName,
    this.problem,
  });

  final bool isSubmitting;

  /// The answer to the name question; null until the person chooses.
  final bool? keepName;
  final ClosureProblem? problem;
}

class AccountClosureController extends StateNotifier<AccountClosureState> {
  AccountClosureController(this._ref) : super(const AccountClosureState());

  final Ref _ref;

  void answerNameQuestion(bool keepName) => state = AccountClosureState(
        keepName: keepName,
        problem: state.problem == ClosureProblem.nameAnswerMissing
            ? null
            : state.problem,
      );

  Future<void> close({
    required AccountClosureKind kind,
    required String password,
    required bool askKeepName,
    required List<String> archiveCircleIds,
  }) async {
    if (state.isSubmitting) return;
    final keepName = state.keepName;
    if (kind == AccountClosureKind.deletion &&
        askKeepName &&
        keepName == null) {
      return _stop(ClosureProblem.nameAnswerMissing);
    }
    if (password.isEmpty) return _stop(ClosureProblem.passwordMissing);

    final sessionId = _ref.read(authControllerProvider).sessionId;
    final user = _ref.read(firebaseAuthProvider).currentUser;
    if (sessionId == null || user == null) {
      return _stop(ClosureProblem.notCompleted);
    }
    final unanswered = _ref.read(unansweredClosureProvider.notifier);
    final mayBeClosed = unanswered.state?.sessionId == sessionId;
    // Read before waiting: losing the session disposes this controller.
    final closed = _ref.read(closedAccountProvider.notifier);
    final auth = _ref.read(authControllerProvider.notifier);
    final api = _ref.read(profileApiClientProvider);

    // The result is published before the session is cleared, so that losing
    // the session never shows the welcome screen first.
    Future<void> finish(ClosedAccount account) async {
      unanswered.state = null;
      if (!mounted && closed.state == null) return;
      closed.state = account;
      await auth.clearClosedAccountSession(sessionId);
    }

    // An earlier request may have closed the account, so only an answer that
    // proves the opposite may say that nothing changed.
    void stop(ClosureProblem problem) => _stop(mayBeClosed &&
            (problem == ClosureProblem.notCompleted ||
                problem == ClosureProblem.offline)
        ? ClosureProblem.unknownOutcome
        : problem);

    state = AccountClosureState(isSubmitting: true, keepName: keepName);
    try {
      await user.reauthenticateWithCredential(EmailAuthProvider.credential(
          email: user.email ?? '', password: password));
      final token = await user.getIdToken(true);
      if (!mounted) return;
      if (token == null ||
          token.isEmpty ||
          _ref.read(authControllerProvider).sessionId != sessionId) {
        return stop(ClosureProblem.notCompleted);
      }
      unanswered.state = (kind: kind, sessionId: sessionId);
      final eraseAfter = await api.closeAccount(
        kind,
        firebaseIdToken: token,
        sessionId: sessionId,
        keepName: askKeepName ? keepName : null,
        archiveCircleIds: archiveCircleIds,
      );
      await finish(ClosedAccount(kind, eraseAfter: eraseAfter));
    } on FirebaseAuthException catch (error) {
      stop(_problemFromFirebase(error.code));
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      if (status == 401 && mayBeClosed) {
        return finish(ClosedAccount(kind, isCertain: false));
      }
      final problem = _problemFromServer(error);
      if (status == 400 ||
          status == 409 ||
          (!mayBeClosed && problem != ClosureProblem.unknownOutcome)) {
        unanswered.state = null;
      }
      stop(problem);
      if (status == 401 && _errorCode(error) != 'ERR_UNAUTHORIZED') {
        return auth.logout();
      }
    } catch (_) {
      stop(ClosureProblem.unknownOutcome);
    }
  }

  void _stop(ClosureProblem problem) {
    if (!mounted) return;
    state = AccountClosureState(keepName: state.keepName, problem: problem);
    if (problem == ClosureProblem.circlesChanged ||
        problem == ClosureProblem.circleInSession ||
        problem == ClosureProblem.unavailable ||
        problem == ClosureProblem.nameAnswerMissing) {
      _ref.invalidate(accountClosureStatusProvider);
    }
  }

  ClosureProblem _problemFromFirebase(String code) => switch (code) {
        'wrong-password' ||
        'invalid-credential' =>
          ClosureProblem.wrongPassword,
        'network-request-failed' => ClosureProblem.offline,
        _ => ClosureProblem.notCompleted,
      };

  ClosureProblem _problemFromServer(DioException error) {
    final status = error.response?.statusCode;
    if (status == null) {
      return error.type == DioExceptionType.connectionTimeout
          ? ClosureProblem.notCompleted
          : ClosureProblem.unknownOutcome;
    }
    return switch ((status, _errorCode(error))) {
      (400, _) when _invalidFields(error).contains('keep_name') =>
        ClosureProblem.nameAnswerMissing,
      (401, 'ERR_UNAUTHORIZED') => ClosureProblem.signInTooOld,
      (_, 'ERR_ACCOUNT_IN_SESSION') => ClosureProblem.inLiveSession,
      (_, 'ERR_CIRCLE_SESSION_ACTIVE') => ClosureProblem.circleInSession,
      (_, 'ERR_CIRCLES_UNSETTLED') => ClosureProblem.circlesChanged,
      (_, 'ERR_CONFLICT') => ClosureProblem.unavailable,
      _ => ClosureProblem.notCompleted,
    };
  }

  Map<String, dynamic> _errorBody(DioException error) {
    final data = error.response?.data;
    final body = data is Map<String, dynamic> ? data['error'] : null;
    return body is Map<String, dynamic> ? body : const {};
  }

  String? _errorCode(DioException error) =>
      _errorBody(error)['code'] as String?;

  Iterable<Object?> _invalidFields(DioException error) {
    final fields = _errorBody(error)['fields'];
    return fields is Map ? fields.keys : const [];
  }
}

final accountClosureControllerProvider = StateNotifierProvider.autoDispose<
    AccountClosureController, AccountClosureState>(
  AccountClosureController.new,
);
