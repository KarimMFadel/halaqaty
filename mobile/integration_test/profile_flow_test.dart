import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';
import 'package:halaqaty_mobile/features/auth/presentation/auth_screens.dart';
import 'package:halaqaty_mobile/features/profile/application/profile_controller.dart';
import 'package:halaqaty_mobile/features/profile/data/profile_api_client.dart';
import 'package:halaqaty_mobile/features/profile/presentation/profile_screen.dart';
import 'package:integration_test/integration_test.dart';
import '../test/helpers/birth_date.dart';
import '../test/helpers/floating_menu.dart';
import '../test/helpers/halaqaty_test_app.dart';

class _IntegrationAuthNotifier extends StateNotifier<AuthState>
    implements AuthController {
  _IntegrationAuthNotifier({this.newAccount = false})
      : super(const AuthState(status: AuthStatus.unauthenticated));

  /// Signs in to an account that has no date of birth yet (ADR-040).
  final bool newAccount;

  @override
  Future<TermsAcceptance> acceptTerms() async => TermsAcceptance.accepted;

  @override
  void applySavedProfile({required String timezone, int? birthYear}) {
    final user = state.user;
    if (user == null) return;
    state = state.copyWith(
      user: BackendUser(
        termsVersion: currentTermsVersion,
        id: user.id,
        firebaseUid: user.firebaseUid,
        displayName: user.displayName,
        preferredLanguage: user.preferredLanguage,
        timezone: timezone,
        birthYear: birthYear ?? user.birthYear,
        createdAt: user.createdAt,
      ),
    );
  }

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

  bool signInCalled = false;

  @override
  Future<void> signIn({
    required String email,
    required String password,
  }) async {
    signInCalled = true;
    state = AuthState(
      status: AuthStatus.authenticated,
      sessionId: 'session-123',
      user: newAccount
          ? BackendUser(
              termsVersion: currentTermsVersion,
              id: 'user-1',
              firebaseUid: 'firebase-1',
              displayName: 'Ali',
              preferredLanguage: 'ar',
              createdAt: DateTime.parse('2026-01-01T00:00:00Z'),
            )
          : null,
    );
  }

  @override
  Future<void> register({
    required String email,
    required String password,
    required String displayName,
    required String preferredLanguage,
  }) async {}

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
    state = const AuthState(status: AuthStatus.unauthenticated);
  }
}

class _IntegrationProfileNotifier extends StateNotifier<ProfileState>
    implements ProfileController {
  _IntegrationProfileNotifier({this.birthYear = 2001, this.onSaved})
      : super(const ProfileState());

  /// The stored year; null for an account that never completed the profile.
  final int? birthYear;

  /// What the real provider does with a saved profile: tell the session.
  final void Function(ProfileUser)? onSaved;

  bool updateCalled = false;
  UpdateProfileRequest? lastRequest;

  @override
  Future<void> loadProfile() async {
    state = ProfileState(
      profile: ProfileUser(
        id: 'user-1',
        firebaseUid: 'firebase-1',
        fullName: 'Ali Mahmoud',
        displayName: 'Ali',
        bio: 'Old bio',
        country: 'EG',
        preferredLanguage: 'ar',
        phone: '',
        birthYear: birthYear,
        createdAt: DateTime.parse('2026-01-01T00:00:00Z'),
      ),
    );
  }

  @override
  Future<bool> updateProfile({required UpdateProfileRequest request}) async {
    updateCalled = true;
    lastRequest = request;
    state = state.copyWith(
      profile: ProfileUser(
        id: 'user-1',
        firebaseUid: 'firebase-1',
        fullName: request.fullName,
        displayName: request.displayName ?? 'Ali',
        bio: request.bio,
        country: request.country,
        preferredLanguage: request.preferredLanguage ?? 'ar',
        phone: request.phone,
        birthYear: int.tryParse(request.birthDate?.split('-').first ?? '') ??
            birthYear,
        createdAt: DateTime.parse('2026-01-01T00:00:00Z'),
      ),
    );
    onSaved?.call(state.profile!);
    return true;
  }
}

class _FlowApp extends ConsumerWidget {
  const _FlowApp();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authControllerProvider);
    if (!authState.isAuthenticated) {
      return const LoginScreen();
    }
    // As the app router does: no date of birth, only the completion form.
    if (authState.needsProfileCompletion) {
      return const ProfileScreen(isCompletion: true);
    }
    return const ProfileScreen();
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('login then view/edit profile flow', (tester) async {
    final authNotifier = _IntegrationAuthNotifier();
    final profileNotifier = _IntegrationProfileNotifier();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((_) => authNotifier),
          profileControllerProvider.overrideWith((_) => profileNotifier),
        ],
        child: const HalaqatyTestApp(home: _FlowApp()),
      ),
    );

    await tester.enterText(find.byKey(const Key('emailField')), 'a@b.com');
    await tester.enterText(
        find.byKey(const Key('passwordField')), 'password123');
    await tester.tap(find.byKey(const Key('submitButton')));
    await tester.pumpAndSettle();

    expect(authNotifier.signInCalled, isTrue);
    expect(find.byKey(const Key('profileSaveButton')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('profileIdentitySummary')),
        matching: find.text('Ali Mahmoud'),
      ),
      findsOneWidget,
    );

    await tester.enterText(
      find.byKey(const Key('profileFullNameField')),
      'Ahmad Kareem',
    );
    await searchInMenu(tester, 'Country', 'saudi', 'Saudi Arabia');
    await tester.enterText(
      find.byKey(const Key('profileBioField')),
      'Updated bio',
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('profileSaveButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('profileSaveButton')));
    await tester.pumpAndSettle();

    expect(profileNotifier.updateCalled, isTrue);
    expect(profileNotifier.lastRequest?.fullName, 'Ahmad Kareem');
    expect(profileNotifier.lastRequest?.country, 'SA');
    expect(profileNotifier.lastRequest?.bio, 'Updated bio');
    // The saved year stays; an empty date is not sent (OQ-069).
    expect(profileNotifier.lastRequest?.birthDate, isNull);
  });

  testWidgets('a new account completes the profile before anything else',
      (tester) async {
    final authNotifier = _IntegrationAuthNotifier(newAccount: true);
    final profileNotifier = _IntegrationProfileNotifier(
      birthYear: null,
      onSaved: (profile) => authNotifier.applySavedProfile(
        timezone: profile.timezone,
        birthYear: profile.birthYear,
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((_) => authNotifier),
          profileControllerProvider.overrideWith((_) => profileNotifier),
        ],
        child: const HalaqatyTestApp(home: _FlowApp()),
      ),
    );

    await tester.enterText(find.byKey(const Key('emailField')), 'a@b.com');
    await tester.enterText(
        find.byKey(const Key('passwordField')), 'password123');
    await tester.tap(find.byKey(const Key('submitButton')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('profileCompletionIntro')), findsOneWidget);
    expect(find.byKey(const Key('profileProgressEntry')), findsNothing);
    expect(find.byKey(const Key('logoutButton')), findsOneWidget);

    await searchInMenu(tester, 'Country', 'مصر', 'Egypt');
    await chooseBirthDate(tester, 1, 6, 1995);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('profileSaveButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('profileSaveButton')));
    await tester.pumpAndSettle();

    expect(profileNotifier.lastRequest?.birthDate, '1995-06-01');
    expect(authNotifier.state.needsProfileCompletion, isFalse);
    expect(find.byKey(const Key('profileCompletionIntro')), findsNothing);
  });
}
