import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';

/// A minimal [StateNotifier] that stands in for [AuthController] in widget
/// tests: no Firebase, Dio, or platform-plugin calls are made. Widgets that
/// fall back to `authControllerProvider` for the current user can be tested
/// without initializing Firebase.
class StubAuthNotifier extends StateNotifier<AuthState>
    implements AuthController {
  StubAuthNotifier({AuthState? initialState})
      : super(initialState ??
            const AuthState(status: AuthStatus.unauthenticated));

  void becomeAuthenticated(String sessionId) {
    state = AuthState(status: AuthStatus.authenticated, sessionId: sessionId);
  }

  /// What a late read of the account does after an offline start.
  void learnUser(BackendUser user) => state = state.copyWith(user: user);

  void becomeUnauthenticated() {
    state = const AuthState(status: AuthStatus.unauthenticated);
  }

  @override
  Future<void> register({
    required String email,
    required String password,
    required String displayName,
    required String preferredLanguage,
  }) async {}

  @override
  Future<void> signIn({
    required String email,
    required String password,
  }) async {}

  @override
  Future<void> signOut() => logout();

  @override
  void forgetEndedSignIn() {}

  @override
  Future<void> logout() async {}

  @override
  Future<void> clearClosedAccountSession(String sessionId) async {}

  @override
  Future<void> registerCurrentFcmToken([String? firebaseIdToken]) async {}

  @override
  Future<TermsAcceptance> acceptTerms() async => TermsAcceptance.accepted;

  @override
  void applySavedProfile({required String timezone, int? birthYear}) {}

  @override
  Future<void> restoreAccount() async {}

  @override
  Future<void> finishAccountReturn() async {}

  @override
  Future<void> leaveAccountReturn() async {}

  @override
  Future<void> loadMissingUser({required bool Function() canApply}) async {}

  @override
  Future<void> requestClosedAccountDeletion() async {}
}
