import 'dart:io';
import 'dart:math';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/app/app_locale_controller.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/app/router.dart';
import 'package:halaqaty_mobile/features/profile/application/account_closure_controller.dart';
import 'package:halaqaty_mobile/features/profile/presentation/profile_screen.dart';
import 'package:halaqaty_mobile/firebase_options.dart';
import 'package:integration_test/integration_test.dart';

import '../test/helpers/halaqaty_test_app.dart';
import 'helpers/disposable_accounts.dart' show localAndroidApiBaseUrls;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('F-001 closes a disposable Firebase student', (tester) async {
    const suppliedEmail = String.fromEnvironment('F001_DELETE_EMAIL');
    const suppliedPassword = String.fromEnvironment('F001_DELETE_PASSWORD');
    const register = bool.fromEnvironment('F001_DELETE_REGISTER');
    expect(suppliedEmail.isEmpty, suppliedPassword.isEmpty,
        reason: 'Provide both disposable credentials or neither.');
    if (!register && suppliedEmail.isEmpty) {
      markTestSkipped('Disposable F001 Firebase test credentials are missing.');
      return;
    }
    final synthetic = register && suppliedEmail.isEmpty;
    if (synthetic) {
      const apiBaseUrl = String.fromEnvironment('API_BASE_URL');
      expect(Platform.isAndroid, isTrue,
          reason: 'Synthetic registration is restricted to Android.');
      expect(
        apiBaseUrl.isEmpty || localAndroidApiBaseUrls.contains(apiBaseUrl),
        isTrue,
        reason: 'Synthetic registration requires the local emulator API.',
      );
    }
    String randomHex(int bytes, Random random) => List.generate(
          bytes,
          (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
        ).join();
    final random = synthetic ? Random.secure() : null;
    final email = synthetic
        ? 'f001-delete-${randomHex(16, random!)}@example.com'
        : suppliedEmail;
    final password =
        synthetic ? 'Aa1!${randomHex(24, random!)}' : suppliedPassword;

    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    if (synthetic) {
      final options = Firebase.app().options;
      expect(options.projectId, DefaultFirebaseOptions.android.projectId);
      expect(options.appId, DefaultFirebaseOptions.android.appId);
    }
    final container = ProviderContainer(
      overrides: [
        platformLocaleProvider.overrideWithValue(const Locale('en')),
      ],
    );
    addTearDown(container.dispose);

    var registrationAttempted = false;
    String? syntheticUid;
    if (synthetic) {
      expect(FirebaseAuth.instance.currentUser, isNull,
          reason:
              'Synthetic registration requires a signed-out Firebase client.');
      addTearDown(() async {
        // Closing keeps the identity for 30 days, so the test removes it.
        if (!registrationAttempted) return;
        var user = FirebaseAuth.instance.currentUser;
        if (user == null) {
          try {
            user = (await FirebaseAuth.instance.signInWithEmailAndPassword(
              email: email,
              password: password,
            ))
                .user;
          } on FirebaseAuthException catch (error) {
            if (error.code == 'user-not-found') return;
            rethrow;
          }
        }
        if (user == null ||
            user.email != email ||
            (syntheticUid != null && user.uid != syntheticUid)) {
          throw StateError('Synthetic identity cleanup could not be verified.');
        }
        await user.delete();
      });
    }

    final auth = container.read(authControllerProvider.notifier);
    if (register) {
      try {
        if (synthetic) registrationAttempted = true;
        await auth.register(
          email: email,
          password: password,
          displayName: 'Disposable deletion test',
          preferredLanguage: 'en',
        );
      } finally {
        if (synthetic) {
          final user = FirebaseAuth.instance.currentUser;
          if (user?.email == email) syntheticUid = user?.uid;
        }
      }
    } else {
      await auth.signIn(email: email, password: password);
    }
    expect(
      container.read(authControllerProvider).isAuthenticated,
      isTrue,
      reason:
          'Sign-in failed: ${container.read(authControllerProvider).errorMessage}',
    );

    // A new account has no date of birth yet, so the app holds it on the
    // profile completion screen, which still offers closing it (ADR-040).
    final needsProfile =
        container.read(authControllerProvider).needsProfileCompletion;
    final router = buildHalaqatyRouter(
      AuthStatus.authenticated,
      isAccountClosed: () => container.read(closedAccountProvider) != null,
      needsProfileCompletion: needsProfile,
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: HalaqatyTestApp.router(
        brightness: Brightness.light,
        routerConfig: router,
      ),
    ));
    router.go('/profile');
    await tester.pumpAndSettle();
    if (needsProfile) {
      expect(router.state.matchedLocation, profileCompletionPath);
      expect(find.byKey(const Key('profileCompletionIntro')), findsOneWidget);
    }

    for (final key in ['deleteAccountTile', 'closureChoice_deletion']) {
      await tester.ensureVisible(find.byKey(Key(key)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
    }
    await tester.enterText(
        find.byKey(const Key('closurePasswordField')), password);
    final confirm = find.byKey(const Key('closureConfirmButton'));
    await tester.ensureVisible(confirm);
    await tester.tap(confirm);
    await tester.runAsync(() async {
      final deadline = DateTime.now().add(const Duration(seconds: 30));
      // The session is marked signed out before Firebase finishes signing out.
      while ((container.read(authControllerProvider).status !=
                  AuthStatus.unauthenticated ||
              FirebaseAuth.instance.currentUser != null) &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    });
    await tester.pumpAndSettle();

    expect(container.read(authControllerProvider).status,
        AuthStatus.unauthenticated);
    expect(FirebaseAuth.instance.currentUser, isNull);
    final closed = container.read(closedAccountProvider);
    expect(closed?.isCertain, isTrue);
    expect(closed?.eraseAfter?.isAfter(DateTime.now()), isTrue);
    expect(find.text('Your account is closed'), findsOneWidget);

    // Signing in again finds the account waiting for erasure. Firebase
    // auth_time has whole seconds, so the new sign-in waits past the closure.
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 2100)));
    await tester.tap(find.byKey(const Key('accountClosedDone')));
    await tester.pumpAndSettle();
    await tester.runAsync(() => auth.signIn(email: email, password: password));
    final back = container.read(authControllerProvider).accountReturn;
    expect(back?.eraseAfter, closed?.eraseAfter,
        reason: container.read(authControllerProvider).errorMessage);
    expect(FirebaseAuth.instance.currentUser?.email, email);

    final returning =
        buildHalaqatyRouter(AuthStatus.unauthenticated, isReturning: true);
    addTearDown(returning.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: HalaqatyTestApp.router(
        brightness: Brightness.light,
        routerConfig: returning,
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Your account is closed'), findsOneWidget);
    // Large text can put it below the screen.
    await tester.ensureVisible(find.byKey(const Key('accountReturnRestore')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('accountReturnRestore')));
    await tester.runAsync(() async {
      final deadline = DateTime.now().add(const Duration(seconds: 30));
      while (container.read(authControllerProvider).accountReturn?.restored !=
              true &&
          container.read(authControllerProvider).accountReturn?.problem ==
              null &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    });
    await tester.pumpAndSettle();
    expect(
        container.read(authControllerProvider).accountReturn?.problem, isNull);
    expect(
        find.text('Your account is back, and the erasure date is cancelled.'),
        findsOneWidget);
    // Large text can put it below the screen.
    await tester.ensureVisible(find.byKey(const Key('accountReturnContinue')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('accountReturnContinue')));
    await tester.runAsync(() async {
      final deadline = DateTime.now().add(const Duration(seconds: 30));
      while (!container.read(authControllerProvider).isAuthenticated &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    });
    expect(container.read(authControllerProvider).isAuthenticated, isTrue);
  });
}
