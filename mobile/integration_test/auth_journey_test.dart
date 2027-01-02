import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/identity/identity_provider.dart';
import 'package:integration_test/integration_test.dart';

import 'package:halaqaty_mobile/app/app_locale_controller.dart';
import 'package:halaqaty_mobile/app/router.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/auth/presentation/account_return_screen.dart';
import 'package:halaqaty_mobile/features/auth/presentation/auth_screens.dart';
import '../test/helpers/fake_identity.dart';
import '../test/helpers/halaqaty_test_app.dart';

class _IntegrationAuthNotifier extends StateNotifier<AuthState>
    implements AuthController {
  @override
  Future<TermsAcceptance> acceptTerms() async => TermsAcceptance.accepted;

  @override
  void applySavedProfile({required String timezone, int? birthYear}) {}

  @override
  Future<void> restoreAccount() async {
    state = state.copyWith(
        sessionId: 'restored',
        accountReturn: AccountReturn(
            eraseAfter: state.accountReturn!.eraseAfter, restored: true));
  }

  @override
  Future<void> finishAccountReturn() async {
    state = state.copyWith(
        status: AuthStatus.authenticated, clearAccountReturn: true);
  }

  @override
  Future<void> leaveAccountReturn() async {}

  @override
  Future<void> loadMissingUser({required bool Function() canApply}) async {}

  @override
  Future<void> requestClosedAccountDeletion() async {}

  _IntegrationAuthNotifier()
      : super(const AuthState(status: AuthStatus.unauthenticated));

  bool registerCalled = false;
  bool logoutCalled = false;

  @override
  Future<void> register({
    required String email,
    required String password,
    required String displayName,
    required String preferredLanguage,
  }) async {
    registerCalled = true;
    state = const AuthState(
      status: AuthStatus.authenticated,
      sessionId: 'integration-session',
    );
  }

  @override
  Future<void> signIn({
    required String email,
    required String password,
  }) async {
    state = const AuthState(
      status: AuthStatus.authenticated,
      sessionId: 'integration-session',
    );
  }

  @override
  Future<void> registerCurrentFcmToken([String? firebaseIdToken]) async {}

  @override
  Future<void> clearClosedAccountSession(String sessionId) => logout();

  @override
  Future<void> signOut() => logout();

  @override
  void forgetEndedSignIn() {}

  @override
  Future<void> logout() async {
    logoutCalled = true;
    state = const AuthState(status: AuthStatus.unauthenticated);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('register then logout journey updates auth state',
      (WidgetTester tester) async {
    final notifier = _IntegrationAuthNotifier();
    var registered = false;
    var loggedOut = false;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [authControllerProvider.overrideWith((_) => notifier)],
        child: HalaqatyTestApp(
          home: Directionality(
            textDirection: TextDirection.ltr,
            child: RegisterScreen(onSuccess: () => registered = true),
          ),
        ),
      ),
    );

    await tester.enterText(
      find.byKey(const Key('displayNameField')),
      'Ahmad',
    );
    await tester.enterText(find.byKey(const Key('emailField')), 'a@b.com');
    await tester.enterText(
      find.byKey(const Key('passwordField')),
      'password123',
    );

    // Large text can put it below the screen, and the open keyboard moves
    // the form after scrolling.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('submitButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('submitButton')));
    await tester.pumpAndSettle();

    expect(notifier.registerCalled, isTrue);
    expect(registered, isTrue);
    expect(notifier.state.isAuthenticated, isTrue);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [authControllerProvider.overrideWith((_) => notifier)],
        child: HalaqatyTestApp(
          home: Directionality(
            textDirection: TextDirection.ltr,
            child: LogoutButton(onLoggedOut: () => loggedOut = true),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('logoutButton')));
    await tester.pumpAndSettle();

    expect(notifier.logoutCalled, isTrue);
    expect(loggedOut, isTrue);
    expect(notifier.state.status, AuthStatus.unauthenticated);
  });

  testWidgets('restoring a closed account opens it after Continue',
      (WidgetTester tester) async {
    final notifier = _IntegrationAuthNotifier()
      ..state = AuthState(
          status: AuthStatus.unauthenticated,
          accountReturn: AccountReturn(eraseAfter: DateTime.utc(2027, 1, 19)));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [authControllerProvider.overrideWith((_) => notifier)],
        child: const HalaqatyTestApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: AccountReturnScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('حسابك مغلق'), findsOneWidget);

    // Large text can put it below the screen.
    await tester.ensureVisible(find.byKey(const Key('accountReturnRestore')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('accountReturnRestore')));
    await tester.pumpAndSettle();
    expect(find.text('عاد حسابك، وأُلغي موعد المحو.'), findsOneWidget);
    expect(notifier.state.isAuthenticated, isFalse);

    // Large text can put it below the screen.
    await tester.ensureVisible(find.byKey(const Key('accountReturnContinue')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('accountReturnContinue')));
    await tester.pumpAndSettle();
    expect(notifier.state.isAuthenticated, isTrue);
    expect(notifier.state.sessionId, 'restored');
  });

  testWidgets('a forgotten password is reset from sign-in, then back to it',
      (WidgetTester tester) async {
    final firebaseAuth = FakeIdentity();
    final router = buildHalaqatyRouter(AuthStatus.unauthenticated);
    addTearDown(router.dispose);

    Future<void> tapVisible(String key) async {
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      // Large text can put it below the screen.
      await tester.ensureVisible(find.byKey(Key(key)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider
              .overrideWith((_) => _IntegrationAuthNotifier()),
          identityProvider.overrideWithValue(firebaseAuth),
          platformLocaleProvider.overrideWithValue(const Locale('ar')),
        ],
        child: HalaqatyTestApp.router(
          routerConfig: router,
          builder: (context, child) =>
              Directionality(textDirection: TextDirection.rtl, child: child!),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tapVisible('openLogin');
    await tester.enterText(find.byKey(const Key('emailField')), 'a@b.com');
    await tapVisible('forgotPasswordLink');
    await tapVisible('passwordResetSendButton');

    expect(firebaseAuth.requestedEmails, ['a@b.com']);
    expect(firebaseAuth.requestedLanguages, ['ar']);

    await tapVisible('passwordResetBackToLogin');
    expect(find.byType(LoginScreen), findsOneWidget);
  });
}
