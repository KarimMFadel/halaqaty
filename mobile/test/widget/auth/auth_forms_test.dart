import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/app/app_locale_controller.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/core/identity/identity_provider.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/auth/presentation/auth_screens.dart';

// ---------------------------------------------------------------------------
// Stub StateNotifier — avoids Firebase/Dio in widget tests
// ---------------------------------------------------------------------------

/// A minimal [StateNotifier] that stands in for [AuthController] in widget
/// tests. It records calls and transitions state deterministically — no
/// network or platform-plugin calls are made.
class _StubAuthNotifier extends StateNotifier<AuthState>
    implements AuthController {
  _StubAuthNotifier(
      {this.submitError,
      this.hangSubmit = false,
      this.authenticatedError = false,
      this.accountReturn,
      this.logoutError})
      : super(const AuthState(status: AuthStatus.unauthenticated));

  /// When set, register/signIn finish unauthenticated with this message.
  String? submitError;

  /// When true, register/signIn hold `isLoading` forever (loading state).
  final bool hangSubmit;
  final bool authenticatedError;

  /// When set, register/signIn reach an account waiting for erasure.
  final AccountReturn? accountReturn;
  final String? logoutError;

  bool registerCalled = false;
  bool signInCalled = false;
  String? lastDisplayName;
  String? lastPreferredLanguage;
  String? lastEmail;
  String? lastPassword;

  @override
  Future<void> register({
    required String email,
    required String password,
    required String displayName,
    required String preferredLanguage,
  }) async {
    registerCalled = true;
    lastDisplayName = displayName;
    lastPreferredLanguage = preferredLanguage;
    lastEmail = email;
    lastPassword = password;
    await _applySubmit();
  }

  @override
  Future<void> signIn({
    required String email,
    required String password,
  }) async {
    signInCalled = true;
    lastEmail = email;
    lastPassword = password;
    await _applySubmit();
  }

  Future<void> _applySubmit() async {
    if (hangSubmit) {
      state = state.copyWith(isLoading: true);
      return Completer<void>().future;
    }
    final error = submitError;
    if (error != null) {
      state = AuthState(
        status: authenticatedError
            ? AuthStatus.authenticated
            : AuthStatus.unauthenticated,
        sessionId: authenticatedError ? 'existing-session' : null,
        errorMessage: error,
      );
      return;
    }
    if (accountReturn != null) {
      state = state.copyWith(accountReturn: accountReturn);
      return;
    }
    state = const AuthState(
      status: AuthStatus.authenticated,
      sessionId: 'stub-session',
    );
  }

  @override
  Future<void> clearClosedAccountSession(String sessionId) => logout();

  @override
  Future<void> signOut() => logout();

  @override
  void forgetEndedSignIn() {}

  @override
  Future<void> logout() async {
    if (logoutError != null) {
      state = AuthState(
          status: logoutError == authLocalCleanupError
              ? AuthStatus.unauthenticated
              : AuthStatus.authenticated,
          sessionId: 'existing',
          errorMessage: logoutError);
      return;
    }
    state = const AuthState(status: AuthStatus.unauthenticated);
  }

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

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

Widget _buildRegisterScreen(
  _StubAuthNotifier stub, {
  TextDirection direction = TextDirection.ltr,
  VoidCallback? onSuccess,
  String language = 'ar',
}) {
  return ProviderScope(
    overrides: [
      authControllerProvider.overrideWith((_) => stub),
      platformLocaleProvider.overrideWithValue(Locale(language)),
    ],
    child: MaterialApp(
      builder: (context, child) =>
          Directionality(textDirection: direction, child: child!),
      home: RegisterScreen(onSuccess: onSuccess),
    ),
  );
}

Widget _buildLoginScreen(
  _StubAuthNotifier stub, {
  TextDirection direction = TextDirection.ltr,
  VoidCallback? onSuccess,
}) {
  return ProviderScope(
    overrides: [
      authControllerProvider.overrideWith((_) => stub),
    ],
    child: MaterialApp(
      builder: (context, child) =>
          Directionality(textDirection: direction, child: child!),
      home: LoginScreen(onSuccess: onSuccess),
    ),
  );
}

TextField _field(WidgetTester tester, Key key) => tester.widget<TextField>(
      find.descendant(of: find.byKey(key), matching: find.byType(TextField)),
    );

GoRouter _authFlowRouter(String initialLocation) => GoRouter(
      initialLocation: initialLocation,
      routes: [
        GoRoute(path: '/login', builder: (_, __) => const LoginScreen()),
        GoRoute(path: '/register', builder: (_, __) => const RegisterScreen()),
      ],
    );

Widget _buildRoutedAuthScreens(
  _StubAuthNotifier stub,
  GoRouter router, {
  required TextDirection direction,
}) {
  return ProviderScope(
    overrides: [authControllerProvider.overrideWith((_) => stub)],
    child: MaterialApp.router(
      routerConfig: router,
      builder: (context, child) =>
          Directionality(textDirection: direction, child: child!),
    ),
  );
}

// ---------------------------------------------------------------------------
// Tests: RegisterScreen form validation
// ---------------------------------------------------------------------------

/// What the app told the phone when the form was finished: true offers to save
/// the typed password, false drops it.
List<bool> _saveOffers(WidgetTester tester) => [
      for (final call in tester.testTextInput.log)
        if (call.method == 'TextInput.finishAutofillContext')
          call.arguments as bool,
    ];

void main() {
  for (final isRegistration in [false, true]) {
    testWidgets(
        '${isRegistration ? 'registration' : 'login'} shows an error when already signed in',
        (tester) async {
      final stub = _StubAuthNotifier(
          submitError: 'Sign out before using another account.',
          authenticatedError: true);
      var succeeded = false;
      await tester.pumpWidget(isRegistration
          ? _buildRegisterScreen(stub, onSuccess: () => succeeded = true)
          : _buildLoginScreen(stub, onSuccess: () => succeeded = true));
      if (isRegistration) {
        await tester.enterText(
            find.byKey(const Key('displayNameField')), 'Ahmad');
      }
      await tester.enterText(find.byKey(const Key('emailField')), 'a@b.com');
      await tester.enterText(
          find.byKey(const Key('passwordField')), 'password123');
      await tester.tap(find.byKey(const Key('submitButton')));
      await tester.pump();
      expect(succeeded, isFalse);
      expect(
          find.text('Sign out before using another account.'), findsOneWidget);
    });
  }
  testWidgets('login displays the account conflict in Arabic in RTL',
      (tester) async {
    final stub = _StubAuthNotifier(
        submitError: 'Sign out before using another account.',
        authenticatedError: true);
    await tester
        .pumpWidget(_buildLoginScreen(stub, direction: TextDirection.rtl));
    await tester.enterText(find.byKey(const Key('emailField')), 'a@b.com');
    await tester.enterText(
        find.byKey(const Key('passwordField')), 'password123');
    await tester.tap(find.byKey(const Key('submitButton')));
    await tester.pump();
    expect(find.text('سجّل الخروج قبل استخدام حساب آخر.'), findsOneWidget);
  });
  testWidgets('login localizes notification cleanup failure in RTL',
      (tester) async {
    final stub = _StubAuthNotifier(
        submitError:
            'Unable to safely clear the previous device notification token. Please try again.');
    await tester
        .pumpWidget(_buildLoginScreen(stub, direction: TextDirection.rtl));
    await tester.enterText(find.byKey(const Key('emailField')), 'a@b.com');
    await tester.enterText(
        find.byKey(const Key('passwordField')), 'password123');
    await tester.tap(find.byKey(const Key('submitButton')));
    await tester.pump();
    expect(
        find.text('تعذّر تأمين إشعارات الحساب السابق. يرجى المحاولة مجدداً.'),
        findsOneWidget);
  });
  testWidgets('login never shows raw error text in Arabic', (tester) async {
    final stub = _StubAuthNotifier(submitError: 'internal server error');
    await tester
        .pumpWidget(_buildLoginScreen(stub, direction: TextDirection.rtl));
    await tester.enterText(find.byKey(const Key('emailField')), 'a@b.com');
    await tester.enterText(
        find.byKey(const Key('passwordField')), 'password123');
    await tester.tap(find.byKey(const Key('submitButton')));
    await tester.pump();
    expect(find.text('حدث خطأ. حاول مرة أخرى.'), findsOneWidget);
  });
  testWidgets('failed logout does not call completion', (tester) async {
    final stub = _StubAuthNotifier(logoutError: authLogoutCleanupError);
    var completed = false;
    await tester.pumpWidget(ProviderScope(
        overrides: [authControllerProvider.overrideWith((_) => stub)],
        child: MaterialApp(
            builder: (context, child) =>
                Directionality(textDirection: TextDirection.rtl, child: child!),
            home: Scaffold(
                body: LogoutButton(onLoggedOut: () => completed = true)))));
    await tester.tap(find.byKey(const Key('logoutButton')));
    await tester.pump();
    expect(completed, isFalse);
  });
  testWidgets('local logout cleanup failure does not call completion',
      (tester) async {
    final stub = _StubAuthNotifier(logoutError: authLocalCleanupError);
    var completed = false;
    await tester.pumpWidget(ProviderScope(
        overrides: [authControllerProvider.overrideWith((_) => stub)],
        child: MaterialApp(
            home: Scaffold(
                body: LogoutButton(onLoggedOut: () => completed = true)))));
    await tester.tap(find.byKey(const Key('logoutButton')));
    await tester.pump();
    expect(completed, isFalse);
  });
  group('RegisterScreen — form validation', () {
    testWidgets('empty display_name shows required-field error',
        (WidgetTester tester) async {
      final stub = _StubAuthNotifier();
      await tester.pumpWidget(_buildRegisterScreen(stub));

      // Leave display-name blank; fill other fields so they do not trigger
      // their own errors and obscure the assertion.
      await tester.enterText(find.byKey(const Key('emailField')), 'a@b.com');
      await tester.enterText(
          find.byKey(const Key('passwordField')), 'password123');

      await tester.tap(find.byKey(const Key('submitButton')));
      await tester.pump();

      expect(find.text('Display name is required'), findsOneWidget);
      expect(stub.registerCalled, isFalse);
    });

    testWidgets('display_name with 1 character shows minimum-length error',
        (WidgetTester tester) async {
      final stub = _StubAuthNotifier();
      await tester.pumpWidget(_buildRegisterScreen(stub));

      await tester.enterText(find.byKey(const Key('displayNameField')), 'X');
      await tester.enterText(find.byKey(const Key('emailField')), 'a@b.com');
      await tester.enterText(
          find.byKey(const Key('passwordField')), 'password123');

      await tester.tap(find.byKey(const Key('submitButton')));
      await tester.pump();

      expect(
        find.text('Display name must be at least 2 characters'),
        findsOneWidget,
      );
      expect(stub.registerCalled, isFalse);
    });

    testWidgets(
        'valid display_name does not show any display-name validation error',
        (WidgetTester tester) async {
      final stub = _StubAuthNotifier();
      await tester.pumpWidget(_buildRegisterScreen(stub));

      await tester.enterText(
          find.byKey(const Key('displayNameField')), 'Ahmad');
      await tester.enterText(find.byKey(const Key('emailField')), 'a@b.com');
      await tester.enterText(
          find.byKey(const Key('passwordField')), 'password123');

      // Validate the form without triggering the async Firebase submit — tap
      // and pump a single frame so synchronous form-validation runs but async
      // network/platform calls have not yet executed.
      await tester.tap(find.byKey(const Key('submitButton')));
      await tester.pump();

      expect(find.text('Display name is required'), findsNothing);
      expect(
        find.text('Display name must be at least 2 characters'),
        findsNothing,
      );
    });
  });

  group('RegisterScreen — US5 hierarchy, targets, and direction', () {
    testWidgets('offers the addresses and passwords saved on the phone',
        (WidgetTester tester) async {
      await tester.pumpWidget(_buildRegisterScreen(_StubAuthNotifier()));

      Iterable<String>? hints(String key) => tester
          .widget<EditableText>(find.descendant(
              of: find.byKey(Key(key)), matching: find.byType(EditableText)))
          .autofillHints;
      expect(hints('emailField'), contains(AutofillHints.email));
      expect(hints('passwordField'), [AutofillHints.newPassword]);
      // One group, so the phone fills the address and its password together.
      expect(
        find.ancestor(
            of: find.byKey(const Key('passwordField')),
            matching: find.byType(AutofillGroup)),
        findsOneWidget,
      );
    });

    testWidgets('leaving without an account does not offer the password',
        (WidgetTester tester) async {
      await tester.pumpWidget(_buildRegisterScreen(_StubAuthNotifier()));
      await tester.enterText(find.byKey(const Key('passwordField')), 'secret1');
      await tester.pumpWidget(const SizedBox());

      expect(_saveOffers(tester), [false]);
    });

    testWidgets('a new account offers its password before the form closes',
        (WidgetTester tester) async {
      await tester.pumpWidget(_buildRegisterScreen(_StubAuthNotifier()));
      await tester.enterText(
          find.byKey(const Key('displayNameField')), 'طالب تجربة');
      await tester.enterText(find.byKey(const Key('emailField')), 'a@b.com');
      await tester.enterText(
          find.byKey(const Key('passwordField')), 'secret12');
      await tester.ensureVisible(find.byKey(const Key('submitButton')));
      await tester.tap(find.byKey(const Key('submitButton')));

      expect(_saveOffers(tester), [true]);
    });

    testWidgets('localized sign-in link opens login',
        (WidgetTester tester) async {
      final router = _authFlowRouter('/register');
      addTearDown(router.dispose);
      await tester.pumpWidget(
        _buildRoutedAuthScreens(
          _StubAuthNotifier(),
          router,
          direction: TextDirection.ltr,
        ),
      );

      expect(
        tester.getSize(find.byKey(const Key('registerToLoginLink'))).height,
        greaterThanOrEqualTo(48),
      );
      await tester.ensureVisible(find.text('Already registered? Sign in'));
      await tester.tap(find.text('Already registered? Sign in'));
      await tester.pumpAndSettle();

      expect(find.text('Welcome back to your circles'), findsOneWidget);
    });

    testWidgets('exposes every preserved field and the brand mark',
        (WidgetTester tester) async {
      await tester.pumpWidget(_buildRegisterScreen(_StubAuthNotifier()));

      for (final key in [
        const Key('displayNameField'),
        const Key('emailField'),
        const Key('passwordField'),
        const Key('languageDropdown'),
        const Key('submitButton'),
      ]) {
        expect(find.byKey(key), findsOneWidget);
      }
      expect(find.byType(HalaqatyLogo), findsOneWidget);
    });

    testWidgets('submit is the single dominant filled action and meets 48dp',
        (WidgetTester tester) async {
      await tester.pumpWidget(_buildRegisterScreen(_StubAuthNotifier()));

      expect(find.byType(FilledButton), findsOneWidget);
      expect(
        tester.widget(find.byKey(const Key('submitButton'))),
        isA<FilledButton>(),
      );
      expect(
        tester.getSize(find.byKey(const Key('submitButton'))).height,
        greaterThanOrEqualTo(48),
      );
    });

    testWidgets('submit is disabled with progress while registering',
        (WidgetTester tester) async {
      final stub = _StubAuthNotifier(hangSubmit: true);
      await tester.pumpWidget(_buildRegisterScreen(stub));

      await tester.enterText(
          find.byKey(const Key('displayNameField')), 'Ahmad');
      await tester.enterText(find.byKey(const Key('emailField')), 'a@b.com');
      await tester.enterText(
          find.byKey(const Key('passwordField')), 'password123');
      await tester.tap(find.byKey(const Key('submitButton')));
      await tester.pump();

      final submit = tester.widget<ButtonStyleButton>(
        find.byKey(const Key('submitButton')),
      );
      expect(submit.enabled, isFalse);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(stub.registerCalled, isTrue);
    });

    testWidgets('keyboard flow follows the visual field order',
        (WidgetTester tester) async {
      await tester.pumpWidget(_buildRegisterScreen(_StubAuthNotifier()));

      expect(
        _field(tester, const Key('displayNameField')).textInputAction,
        TextInputAction.next,
      );
      expect(
        _field(tester, const Key('emailField')).textInputAction,
        TextInputAction.next,
      );
      expect(
        _field(tester, const Key('passwordField')).textInputAction,
        TextInputAction.done,
      );
    });

    testWidgets('password visibility toggle has a localized accessible label',
        (WidgetTester tester) async {
      await tester.pumpWidget(_buildRegisterScreen(_StubAuthNotifier()));

      final toggleFinder = find.descendant(
        of: find.byKey(const Key('passwordField')),
        matching: find.byType(IconButton),
      );
      final toggle = tester.widget<IconButton>(toggleFinder);
      expect(toggle.tooltip, isNotNull);
      expect(toggle.tooltip, isNotEmpty);
      final semantics = tester.getSemantics(toggleFinder);
      expect(
          semantics.tooltip.isNotEmpty || semantics.label.isNotEmpty, isTrue);
    });

    testWidgets('submit button exposes its label to screen readers',
        (WidgetTester tester) async {
      await tester.pumpWidget(_buildRegisterScreen(_StubAuthNotifier()));

      final semantics =
          tester.getSemantics(find.byKey(const Key('submitButton')));
      expect(semantics.label, 'Register');
    });

    testWidgets(
        'auth failure shows the branded error snackbar and keeps '
        'entered input', (WidgetTester tester) async {
      final stub =
          _StubAuthNotifier(submitError: IdentityFailureKind.emailInUse.name);
      await tester.pumpWidget(_buildRegisterScreen(stub));

      await tester.enterText(
          find.byKey(const Key('displayNameField')), 'Ahmad');
      await tester.enterText(find.byKey(const Key('emailField')), 'a@b.com');
      await tester.enterText(
          find.byKey(const Key('passwordField')), 'password123');
      await tester.tap(find.byKey(const Key('submitButton')));
      await tester.pump();

      expect(
        find.byKey(const Key('halaqatyErrorSnackBar')),
        findsOneWidget,
      );
      expect(find.text('This email is already used by another account.'),
          findsOneWidget);
      // Non-secret input survives the failed attempt (spec state matrix).
      expect(
          _field(tester, const Key('emailField')).controller?.text, 'a@b.com');
      expect(_field(tester, const Key('displayNameField')).controller?.text,
          'Ahmad');
    });

    testWidgets('Arabic RTL renders localized labels and validation copy',
        (WidgetTester tester) async {
      final stub = _StubAuthNotifier();
      await tester.pumpWidget(
        _buildRegisterScreen(stub, direction: TextDirection.rtl),
      );

      expect(find.text('الاسم المعروض'), findsOneWidget);
      expect(find.text('البريد الإلكتروني'), findsOneWidget);
      expect(find.text('كلمة المرور'), findsOneWidget);
      expect(find.text('اللغة المفضلة'), findsOneWidget);
      expect(find.text('إنشاء حساب'), findsWidgets);

      await tester.tap(find.byKey(const Key('submitButton')));
      await tester.pump();

      expect(find.text('الاسم المعروض مطلوب'), findsOneWidget);
      expect(find.text('البريد مطلوب'), findsOneWidget);
      expect(find.text('كلمة المرور مطلوبة'), findsOneWidget);
      expect(stub.registerCalled, isFalse);
    });

    for (final language in ['ar', 'en']) {
      testWidgets(
          'an untouched language field keeps the app language $language',
          (WidgetTester tester) async {
        final stub = _StubAuthNotifier();
        await tester.pumpWidget(_buildRegisterScreen(stub, language: language));
        await tester.enterText(
            find.byKey(const Key('displayNameField')), 'Ahmad');
        await tester.enterText(find.byKey(const Key('emailField')), 'a@b.com');
        await tester.enterText(
            find.byKey(const Key('passwordField')), 'password123');
        await tester.tap(find.byKey(const Key('submitButton')));
        await tester.pump();

        expect(stub.lastPreferredLanguage, language);
      });
    }

    testWidgets('registers with the selected preferred language',
        (WidgetTester tester) async {
      final stub = _StubAuthNotifier();
      await tester.pumpWidget(
        _buildRegisterScreen(stub, direction: TextDirection.rtl),
      );

      await tester.tap(find.byKey(const Key('languageDropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('الإنجليزية').last);
      await tester.pumpAndSettle();

      await tester.enterText(
          find.byKey(const Key('displayNameField')), 'Ahmad');
      await tester.enterText(find.byKey(const Key('emailField')), 'a@b.com');
      await tester.enterText(
          find.byKey(const Key('passwordField')), 'password123');
      await tester.tap(find.byKey(const Key('submitButton')));
      await tester.pump();

      expect(stub.registerCalled, isTrue);
      expect(stub.lastPreferredLanguage, 'en');
    });
  });

  group('LoginScreen — US5 hierarchy, targets, and direction', () {
    testWidgets('offers the addresses and passwords saved on the phone',
        (WidgetTester tester) async {
      await tester.pumpWidget(_buildLoginScreen(_StubAuthNotifier()));

      Iterable<String>? hints(String key) => tester
          .widget<EditableText>(find.descendant(
              of: find.byKey(Key(key)), matching: find.byType(EditableText)))
          .autofillHints;
      expect(hints('emailField'), contains(AutofillHints.email));
      expect(hints('passwordField'), [AutofillHints.password]);
      // One group, so the phone fills the address and its password together.
      expect(
        find.ancestor(
            of: find.byKey(const Key('passwordField')),
            matching: find.byType(AutofillGroup)),
        findsOneWidget,
      );
    });

    testWidgets('a refused password is not offered for saving on leaving',
        (WidgetTester tester) async {
      final stub = _StubAuthNotifier(
          submitError: IdentityFailureKind.wrongCredentials.name);
      await tester.pumpWidget(_buildLoginScreen(stub));
      await tester.enterText(find.byKey(const Key('emailField')), 'a@b.com');
      await tester.enterText(find.byKey(const Key('passwordField')), 'wrong12');
      await tester.tap(find.byKey(const Key('submitButton')));
      await tester.pump();
      await tester.pumpWidget(const SizedBox());

      expect(_saveOffers(tester), [false]);
    });

    testWidgets('an accepted password is offered before the form closes',
        (WidgetTester tester) async {
      await tester.pumpWidget(_buildLoginScreen(_StubAuthNotifier()));
      await tester.enterText(find.byKey(const Key('emailField')), 'a@b.com');
      await tester.enterText(find.byKey(const Key('passwordField')), 'secret1');
      await tester.tap(find.byKey(const Key('submitButton')));

      // Before the next frame, when the router may already close the page.
      expect(_saveOffers(tester), [true]);
    });

    testWidgets('the password of an account waiting for erasure is offered',
        (WidgetTester tester) async {
      await tester.pumpWidget(_buildLoginScreen(_StubAuthNotifier(
          accountReturn: AccountReturn(eraseAfter: DateTime(2027, 2)))));
      await tester.enterText(find.byKey(const Key('emailField')), 'a@b.com');
      await tester.enterText(find.byKey(const Key('passwordField')), 'secret1');
      await tester.tap(find.byKey(const Key('submitButton')));

      expect(_saveOffers(tester), [true]);
    });

    testWidgets('localized create-account link opens registration',
        (WidgetTester tester) async {
      final router = _authFlowRouter('/login');
      addTearDown(router.dispose);
      await tester.pumpWidget(
        _buildRoutedAuthScreens(
          _StubAuthNotifier(),
          router,
          direction: TextDirection.rtl,
        ),
      );

      expect(
        tester.getSize(find.byKey(const Key('loginToRegisterLink'))).height,
        greaterThanOrEqualTo(48),
      );
      await tester.tap(find.text('ليس لديك حساب؟ إنشاء حساب'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('displayNameField')), findsOneWidget);
      expect(find.text('البريد الإلكتروني'), findsOneWidget);
    });

    testWidgets('exposes every preserved field and the brand mark',
        (WidgetTester tester) async {
      await tester.pumpWidget(_buildLoginScreen(_StubAuthNotifier()));

      expect(find.byKey(const Key('emailField')), findsOneWidget);
      expect(find.byKey(const Key('passwordField')), findsOneWidget);
      expect(find.byKey(const Key('submitButton')), findsOneWidget);
      expect(find.byType(HalaqatyLogo), findsOneWidget);
    });

    testWidgets('submit is the single dominant filled action and meets 48dp',
        (WidgetTester tester) async {
      await tester.pumpWidget(_buildLoginScreen(_StubAuthNotifier()));

      expect(find.byType(FilledButton), findsOneWidget);
      expect(
        tester.widget(find.byKey(const Key('submitButton'))),
        isA<FilledButton>(),
      );
      expect(
        tester.getSize(find.byKey(const Key('submitButton'))).height,
        greaterThanOrEqualTo(48),
      );
    });

    testWidgets('empty fields show inline validation and block sign-in',
        (WidgetTester tester) async {
      final stub = _StubAuthNotifier();
      await tester.pumpWidget(_buildLoginScreen(stub));

      await tester.tap(find.byKey(const Key('submitButton')));
      await tester.pump();

      expect(find.text('Email is required'), findsOneWidget);
      expect(find.text('Password is required'), findsOneWidget);
      expect(stub.signInCalled, isFalse);
    });

    testWidgets('valid submit signs in once with a trimmed email',
        (WidgetTester tester) async {
      final stub = _StubAuthNotifier();
      await tester.pumpWidget(_buildLoginScreen(stub));

      await tester.enterText(
          find.byKey(const Key('emailField')), '  a@b.com  ');
      await tester.enterText(find.byKey(const Key('passwordField')), 'secret1');
      await tester.tap(find.byKey(const Key('submitButton')));
      await tester.pump();

      expect(stub.signInCalled, isTrue);
      expect(stub.lastEmail, 'a@b.com');
      expect(stub.lastPassword, 'secret1');
    });

    testWidgets('submit is disabled with progress while signing in',
        (WidgetTester tester) async {
      final stub = _StubAuthNotifier(hangSubmit: true);
      await tester.pumpWidget(_buildLoginScreen(stub));

      await tester.enterText(find.byKey(const Key('emailField')), 'a@b.com');
      await tester.enterText(find.byKey(const Key('passwordField')), 'secret1');
      await tester.tap(find.byKey(const Key('submitButton')));
      await tester.pump();

      final submit = tester.widget<ButtonStyleButton>(
        find.byKey(const Key('submitButton')),
      );
      expect(submit.enabled, isFalse);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(stub.signInCalled, isTrue);
    });

    testWidgets('keyboard flow follows the visual field order',
        (WidgetTester tester) async {
      await tester.pumpWidget(_buildLoginScreen(_StubAuthNotifier()));

      expect(
        _field(tester, const Key('emailField')).textInputAction,
        TextInputAction.next,
      );
      expect(
        _field(tester, const Key('passwordField')).textInputAction,
        TextInputAction.done,
      );
    });

    testWidgets('password visibility toggle has a localized accessible label',
        (WidgetTester tester) async {
      await tester.pumpWidget(_buildLoginScreen(_StubAuthNotifier()));

      final toggleFinder = find.descendant(
        of: find.byKey(const Key('passwordField')),
        matching: find.byType(IconButton),
      );
      final toggle = tester.widget<IconButton>(toggleFinder);
      expect(toggle.tooltip, isNotNull);
      expect(toggle.tooltip, isNotEmpty);
      final semantics = tester.getSemantics(toggleFinder);
      expect(
          semantics.tooltip.isNotEmpty || semantics.label.isNotEmpty, isTrue);
    });

    testWidgets('submit button exposes its label to screen readers',
        (WidgetTester tester) async {
      await tester.pumpWidget(_buildLoginScreen(_StubAuthNotifier()));

      final semantics =
          tester.getSemantics(find.byKey(const Key('submitButton')));
      expect(semantics.label, 'Sign In');
    });

    testWidgets(
        'auth failure shows the branded error snackbar and keeps '
        'the entered email', (WidgetTester tester) async {
      final stub = _StubAuthNotifier(
          submitError: IdentityFailureKind.wrongCredentials.name);
      await tester.pumpWidget(_buildLoginScreen(stub));

      await tester.enterText(find.byKey(const Key('emailField')), 'a@b.com');
      await tester.enterText(find.byKey(const Key('passwordField')), 'secret1');
      await tester.tap(find.byKey(const Key('submitButton')));
      await tester.pump();

      expect(
        find.byKey(const Key('halaqatyErrorSnackBar')),
        findsOneWidget,
      );
      expect(find.text('The email or password is incorrect.'), findsOneWidget);
      expect(
          _field(tester, const Key('emailField')).controller?.text, 'a@b.com');
    });

    for (final isRegistration in [false, true]) {
      testWidgets(
          'an accepted ${isRegistration ? 'registration' : 'sign-in'} takes the '
          'earlier error away', (tester) async {
        final stub = _StubAuthNotifier(submitError: 'invalid-credential');
        await tester.pumpWidget(isRegistration
            ? _buildRegisterScreen(stub)
            : _buildLoginScreen(stub));
        if (isRegistration) {
          await tester.enterText(
              find.byKey(const Key('displayNameField')), 'Ahmad');
        }
        await tester.enterText(find.byKey(const Key('emailField')), 'a@b.com');
        await tester.enterText(
            find.byKey(const Key('passwordField')), 'password123');
        await tester.tap(find.byKey(const Key('submitButton')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('halaqatyErrorSnackBar')), findsOneWidget);

        stub.submitError = null;
        // The error may cover the button of the longer form.
        await tester.showKeyboard(find.byKey(const Key('passwordField')));
        await tester.testTextInput.receiveAction(TextInputAction.done);
        // Long before the error would leave by itself.
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(find.byKey(const Key('halaqatyErrorSnackBar')), findsNothing);
      });
    }

    testWidgets('Arabic RTL renders localized labels and validation copy',
        (WidgetTester tester) async {
      final stub = _StubAuthNotifier();
      await tester.pumpWidget(
        _buildLoginScreen(stub, direction: TextDirection.rtl),
      );

      expect(find.text('البريد الإلكتروني'), findsOneWidget);
      expect(find.text('كلمة المرور'), findsOneWidget);
      expect(find.text('دخول'), findsOneWidget);

      await tester.tap(find.byKey(const Key('submitButton')));
      await tester.pump();

      expect(find.text('البريد مطلوب'), findsOneWidget);
      expect(find.text('كلمة المرور مطلوبة'), findsOneWidget);
      expect(stub.signInCalled, isFalse);
    });
  });

  for (final (direction, text) in [
    (TextDirection.rtl, 'فسنسألك هل يبقى اسمك على سجلاتهم'),
    (TextDirection.ltr, 'we will ask whether it may stay on their records'),
  ]) {
    testWidgets('sign-up explains the teacher name in ${direction.name}',
        (tester) async {
      await tester.pumpWidget(
          _buildRegisterScreen(_StubAuthNotifier(), direction: direction));
      final notice = find.textContaining(text);
      expect(notice, findsOneWidget);
      expect(
          tester.getBottomLeft(notice).dy,
          lessThan(
              tester.getTopLeft(find.byKey(const Key('submitButton'))).dy));
      expect(find.byType(Checkbox), findsNothing);
    });
  }
}
