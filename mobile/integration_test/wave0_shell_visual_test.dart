import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:halaqaty_mobile/app/app_locale_controller.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_discovery_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/profile/application/profile_controller.dart';
import 'package:halaqaty_mobile/features/profile/data/profile_api_client.dart';
import 'package:halaqaty_mobile/main.dart';

import '../test/helpers/home_server.dart';

/// Wave 0 (US1) visual evidence harness: boots the real `MyApp` shell with
/// faked auth/profile/circle providers and captures the splash, welcome,
/// Home states, and Chats tab in Arabic RTL / English LTR × light / dark.
class _Wave0AuthController extends StateNotifier<AuthState>
    implements AuthController {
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

  _Wave0AuthController(super.initialState);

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
}

class _Wave0ProfileController extends StateNotifier<ProfileState>
    implements ProfileController {
  _Wave0ProfileController() : super(const ProfileState());

  @override
  Future<void> loadProfile() async {
    state = ProfileState(
      profile: ProfileUser(
        id: 'visual-user',
        firebaseUid: 'visual-firebase',
        fullName: 'Karim Fadel',
        displayName: 'Karim',
        bio: null,
        country: 'EG',
        preferredLanguage: 'ar',
        phone: null,
        createdAt: DateTime.utc(2026, 1, 1),
      ),
    );
  }

  @override
  Future<bool> updateProfile({required UpdateProfileRequest request}) async =>
      true;
}

class _Wave0CircleApi extends CircleApiClient {
  _Wave0CircleApi() : super(Dio());

  @override
  Future<List<CircleSummary>> listCircles({
    required String firebaseIdToken,
    required String sessionId,
  }) async =>
      const [];

  @override
  Future<CircleDiscoveryPage> discoverCircles({
    required String firebaseIdToken,
    required String sessionId,
    String? query,
    String? cursor,
  }) async =>
      const CircleDiscoveryPage(circles: []);
}

/// Pumps a fresh `MyApp` shell, detaching the old tree first: reparenting
/// the global `_homeNavigatorKey` into a second live GoRouter strands
/// navigation on the splash route.
Future<void> _pumpWave0App(
  WidgetTester tester, {
  required AuthState auth,
  required Locale platformLocale,
  required Brightness brightness,
  HomeServer? home,
}) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
  return tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(platformBrightness: brightness),
      child: ProviderScope(
        overrides: [
          platformLocaleProvider.overrideWithValue(platformLocale),
          authControllerProvider
              .overrideWith((_) => _Wave0AuthController(auth)),
          profileControllerProvider
              .overrideWith((_) => _Wave0ProfileController()),
          circleDiscoveryControllerProvider.overrideWith(
            (_) => CircleDiscoveryController(
              apiClient: _Wave0CircleApi(),
              loadFirebaseIdToken: () async => 'visual-token',
              readAuthState: () => auth,
              logout: () async {},
            ),
          ),
          if (home != null) ...homeOverrides(home),
        ],
        child: const MyApp(),
      ),
    ),
  );
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const authenticated = AuthState(
    status: AuthStatus.authenticated,
    sessionId: 'visual-session',
  );

  /// Pumps until [sentinel] stays visible for 3 consecutive frames, so that a
  /// passing frame is not captured.
  Future<void> pumpUntilShown(
    WidgetTester tester,
    Finder sentinel, {
    String? debugName,
  }) async {
    var stableFrames = 0;
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 200));
      if (sentinel.evaluate().isNotEmpty) {
        stableFrames++;
        if (stableFrames >= 3) {
          return;
        }
      } else {
        stableFrames = 0;
      }
    }
    if (debugName != null) {
      await binding.takeScreenshot('debug_$debugName');
    }
    throw StateError('Sentinel never appeared: $sentinel');
  }

  Future<void> captureMatrix(
    WidgetTester tester,
    IntegrationTestWidgetsFlutterBinding binding,
    Locale locale,
  ) async {
    final lang = locale.languageCode;
    for (final brightness in Brightness.values) {
      final theme = brightness == Brightness.light ? 'light' : 'dark';

      // Splash: authentication still initializing.
      await _pumpWave0App(
        tester,
        auth: const AuthState(status: AuthStatus.unknown),
        platformLocale: locale,
        brightness: brightness,
      );
      await pumpUntilShown(tester, find.byKey(const Key('authInitializing')));
      await binding.takeScreenshot('wave0_splash_${lang}_$theme');

      // Welcome: unauthenticated entry.
      await _pumpWave0App(
        tester,
        auth: const AuthState(status: AuthStatus.unauthenticated),
        platformLocale: locale,
        brightness: brightness,
      );
      await pumpUntilShown(
        tester,
        find.byKey(const Key('openLogin')),
        debugName: 'welcome_${lang}_$theme',
      );
      await binding.takeScreenshot('wave0_welcome_${lang}_$theme');

      for (final (state, home, sentinel) in [
        ('loaded', homeExample('student-normal'), 'homeJourney'),
        ('empty', homeExample('new-account'), 'homeDiscover'),
        ('error', null, 'homeLoadError'),
      ]) {
        await _pumpWave0App(
          tester,
          auth: authenticated,
          platformLocale: locale,
          brightness: brightness,
          home: HomeServer(home),
        );
        await pumpUntilShown(tester, find.byKey(Key(sentinel)));
        await binding.takeScreenshot('wave0_home_${state}_${lang}_$theme');
      }

      // Chats tab empty state inside the shell. The unselected destination
      // icon is a stable, language-independent tap target for this harness.
      await _pumpWave0App(
        tester,
        auth: authenticated,
        platformLocale: locale,
        brightness: brightness,
      );
      await pumpUntilShown(tester, find.byIcon(Icons.forum_outlined));
      await tester.tap(find.byIcon(Icons.forum_outlined));
      await pumpUntilShown(tester, find.byKey(const Key('chatsEmpty')));
      await binding.takeScreenshot('wave0_chats_empty_${lang}_$theme');
    }
  }

  for (final locale in const [Locale('ar'), Locale('en')]) {
    testWidgets('wave0_shell_matrix_${locale.languageCode}', (tester) async {
      await binding.convertFlutterSurfaceToImage();
      await captureMatrix(tester, binding, locale);
    });
  }
}
