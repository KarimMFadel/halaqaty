import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:halaqaty_mobile/app/app_locale_controller.dart';
import 'package:halaqaty_mobile/app/home_screen.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_discovery_controller.dart';
import 'package:halaqaty_mobile/features/circles/application/create_circle_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_discovery_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_load_error.dart';
import 'package:halaqaty_mobile/features/profile/application/profile_controller.dart';
import 'package:halaqaty_mobile/features/profile/data/profile_api_client.dart';
import 'package:halaqaty_mobile/features/profile/presentation/profile_screen.dart';
import 'package:halaqaty_mobile/features/scheduling/application/calendar_controller.dart';
import 'package:halaqaty_mobile/features/scheduling/data/calendar_api_client.dart';
import 'package:halaqaty_mobile/main.dart';

import '../test/helpers/halaqaty_test_app.dart';

/// Wave 5 (T043) on-device UX visual journey: the Screenshot Acceptance
/// Matrix direction/theme ready-state variants for the shell-owned surfaces.
///
/// Every capture runs in Arabic RTL and English LTR, light and dark:
/// standalone home/discovery/profile/error surfaces, the authenticated shell
/// (bottom navigation visible), and the shell's Circles and Chats
/// destinations. Width (320dp/600dp) and 200% text-scale captures are owned
/// by the off-device harness `mobile/tool/wave5_visual_capture_test.dart`
/// while the emulator is shared.

class _VisualCircleApi extends CircleApiClient {
  _VisualCircleApi() : super(Dio());

  static final circle = CircleSummary(
    id: 'visual-circle',
    name: 'حلقة الإتقان',
    description: 'المراجعة: الجزء الخامس',
    maxCapacity: 20,
    genderRestriction: 'mixed',
    language: 'ar',
    createdAt: DateTime.utc(2026, 1, 1),
  );
  static final secondCircle = CircleSummary(
    id: 'visual-circle-2',
    name: 'نور البيان',
    description: 'الحفظ: سورة مريم',
    maxCapacity: 20,
    genderRestriction: 'mixed',
    language: 'ar',
    createdAt: DateTime.utc(2026, 1, 1),
  );

  @override
  Future<List<CircleSummary>> listCircles({
    required String firebaseIdToken,
    required String sessionId,
  }) async =>
      [circle, secondCircle];

  @override
  Future<CircleDiscoveryPage> discoverCircles({
    required String firebaseIdToken,
    required String sessionId,
    String? query,
    String? cursor,
  }) async =>
      CircleDiscoveryPage(circles: [circle, secondCircle]);
}

class _VisualProfileController extends StateNotifier<ProfileState>
    implements ProfileController {
  _VisualProfileController(this.language) : super(const ProfileState());

  final String language;

  @override
  Future<void> loadProfile() async {
    state = ProfileState(
      profile: ProfileUser(
        id: 'visual-user',
        firebaseUid: 'visual-firebase',
        fullName: 'كريم فاضل',
        displayName: 'كريم',
        bio: null,
        country: 'EG',
        preferredLanguage: language,
        phone: null,
        createdAt: DateTime.utc(2026, 1, 1),
      ),
    );
  }

  @override
  Future<bool> updateProfile({required UpdateProfileRequest request}) async =>
      true;
}

class _VisualAuthController extends StateNotifier<AuthState>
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

  _VisualAuthController()
      : super(AuthState(
          status: AuthStatus.authenticated,
          sessionId: 'visual-session',
          user: BackendUser(
            termsVersion: currentTermsVersion,
            id: 'visual-user',
            firebaseUid: 'visual-firebase',
            displayName: 'كريم',
            preferredLanguage: 'ar',
            birthYear: 1990,
            createdAt: DateTime.utc(2026, 1, 1),
          ),
        ));

  @override
  Future<void> registerCurrentFcmToken([String? firebaseIdToken]) async {}

  @override
  Future<void> clearClosedAccountSession(String sessionId) => logout();

  @override
  Future<void> logout() async {}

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

class _VisualCalendarController extends CalendarController {
  _VisualCalendarController()
      : super(
          CalendarApiClient(Dio()),
          () async => (token: 'visual-token', sessionId: 'visual-session'),
          timezone: 'Africa/Cairo',
        ) {
    final startsAt = DateTime.now().toUtc().add(const Duration(days: 1));
    state = CalendarState(
      status: CalendarStatus.ready,
      items: [
        CalendarItem(
          occurrenceKey: 'visual-occurrence',
          circleId: 'visual-circle',
          circleName: 'حلقة الإتقان',
          title: 'مراجعة سورة البقرة',
          startsAt: startsAt,
          endsAt: startsAt.add(const Duration(hours: 1)),
          planningTimezone: 'Africa/Cairo',
          state: 'scheduled',
        ),
        // A teacher's unstarted one-off shows edit and cancel (T070).
        CalendarItem(
          occurrenceKey: 'visual-one-off',
          sessionId: 'visual-one-off',
          version: 1,
          viewerRole: 'teacher',
          circleId: 'visual-circle',
          circleName: 'حلقة الإتقان',
          title: 'جلسة تعويضية',
          startsAt: startsAt.add(const Duration(hours: 3)),
          endsAt: startsAt.add(const Duration(hours: 4)),
          planningTimezone: 'Africa/Cairo',
          state: 'scheduled',
        ),
      ],
    );
  }

  @override
  Future<void> load() async {}
}

CircleDiscoveryController _visualCircleController() =>
    CircleDiscoveryController(
      apiClient: _VisualCircleApi(),
      loadFirebaseIdToken: () async => 'visual-token',
      readAuthState: () => const AuthState(sessionId: 'visual-session'),
      logout: () async {},
    );

List<Override> _visualOverrides(String language) => [
      authControllerProvider.overrideWith((_) => _VisualAuthController()),
      profileControllerProvider
          .overrideWith((_) => _VisualProfileController(language)),
      circleDiscoveryControllerProvider
          .overrideWith((_) => _visualCircleController()),
      calendarControllerProvider
          .overrideWith((_) => _VisualCalendarController()),
    ];

/// Standalone surface scope.
Widget _scope(TextDirection direction, Widget child,
    {required Brightness brightness}) {
  return ProviderScope(
    overrides: _visualOverrides(direction == TextDirection.rtl ? 'ar' : 'en'),
    child: HalaqatyTestApp(
      brightness: brightness,
      home: Directionality(textDirection: direction, child: child),
    ),
  );
}

/// Authenticated shell scope: the real [MyApp] router so the bottom
/// navigation bar is visible. Direction follows the overridden platform
/// locale; brightness follows the platform dispatcher (system theme mode).
Widget _shellScope(Locale locale) {
  final circleApi = _VisualCircleApi();
  return ProviderScope(
    overrides: [
      platformLocaleProvider.overrideWithValue(locale),
      authControllerProvider.overrideWith((_) => _VisualAuthController()),
      profileControllerProvider
          .overrideWith((_) => _VisualProfileController(locale.languageCode)),
      circleDiscoveryControllerProvider
          .overrideWith((_) => _visualCircleController()),
      calendarControllerProvider
          .overrideWith((_) => _VisualCalendarController()),
      createCircleControllerProvider.overrideWith(
        (_) => CreateCircleController(
          apiClient: circleApi,
          loadFirebaseIdToken: () async => 'visual-token',
          readAuthState: () => const AuthState(sessionId: 'visual-session'),
          logout: () async {},
        ),
      ),
    ],
    child: const MyApp(),
  );
}

/// Taps a shell destination by index; the destination widget is tapped rather
/// than its label because NavigationBar renders label text in two subtrees.
Future<void> _openShellDestination(WidgetTester tester, int index) async {
  await tester.tap(
    find
        .descendant(
          of: find.byKey(const Key('appNavigationBar')),
          matching: find.byType(NavigationDestination),
        )
        .at(index),
  );
  await tester.pumpAndSettle();
}

Future<void> _captureHomeActions(WidgetTester tester,
    IntegrationTestWidgetsFlutterBinding binding, String name) async {
  final discover = find.byKey(const Key('homeQuickDiscover'));
  await tester.scrollUntilVisible(discover, 180,
      scrollable: find
          .descendant(
              of: find.byType(HomeScreen), matching: find.byType(Scrollable))
          .first);
  await tester.pumpAndSettle();
  expect(discover.hitTestable(), findsOneWidget);
  final invite = find.byKey(const Key('homeQuickInvite'));
  await Scrollable.ensureVisible(tester.element(invite), alignment: 0.5);
  await tester.pumpAndSettle();
  expect(discover.hitTestable(), findsOneWidget);
  expect(invite.hitTestable(), findsOneWidget);
  await binding.takeScreenshot(name);
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('captures vocalized Arabic and Quranic ornament on device',
      (tester) async {
    await binding.convertFlutterSurfaceToImage();
    for (final brightness in Brightness.values) {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pumpWidget(_scope(
          TextDirection.rtl,
          Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Builder(builder: (context) {
                  return Text(
                    'بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ ۞ الْحَمْدُ لِلَّهِ رَبِّ الْعَالَمِينَ',
                    key: const Key('quranicSpecimen'),
                    style: TextStyle(
                      fontSize: 24,
                      height: 1.5,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  );
                }),
              ),
            ),
          ),
          brightness: brightness));
      await tester.pumpAndSettle();
      final specimen =
          tester.widget<Text>(find.byKey(const Key('quranicSpecimen')));
      final specimenContext =
          tester.element(find.byKey(const Key('quranicSpecimen')));
      final foreground = specimen.style!.color!.computeLuminance();
      final background =
          Theme.of(specimenContext).scaffoldBackgroundColor.computeLuminance();
      final contrast = (foreground > background
          ? (foreground + 0.05) / (background + 0.05)
          : (background + 0.05) / (foreground + 0.05));
      expect(contrast, greaterThanOrEqualTo(4.5));
      await binding.takeScreenshot('ux_quranic_text_${brightness.name}');
    }
  });

  testWidgets('captures standalone surfaces in every direction/theme variant',
      (tester) async {
    await binding.convertFlutterSurfaceToImage();
    for (final direction in TextDirection.values) {
      final directionSuffix = direction == TextDirection.rtl ? 'rtl' : 'ltr';
      for (final brightness in Brightness.values) {
        final themeSuffix = brightness == Brightness.dark ? 'dark' : 'light';
        final suffix = '${directionSuffix}_$themeSuffix';

        await tester.pumpWidget(
          _scope(direction, const HomeScreen(), brightness: brightness),
        );
        await tester.pumpAndSettle();
        expect(
          find.text(
              direction == TextDirection.rtl ? 'أهلاً، كريم' : 'Hello, كريم'),
          findsOneWidget,
        );
        expect(find.byKey(const Key('homeNextSession')), findsOneWidget);
        await binding.takeScreenshot('ux_home_$suffix');
        await _captureHomeActions(tester, binding, 'ux_home_actions_$suffix');

        await tester.pumpWidget(
          _scope(direction, const CircleDiscoveryScreen(),
              brightness: brightness),
        );
        await tester.pumpAndSettle();
        await binding.takeScreenshot('ux_circles_$suffix');

        await tester.pumpWidget(
          _scope(direction, const ProfileScreen(), brightness: brightness),
        );
        await tester.pumpAndSettle();
        await binding.takeScreenshot('ux_profile_$suffix');

        await tester.pumpWidget(
          _scope(
            direction,
            CircleLoadError(
              failure: CircleJoinFailure.network,
              onRetry: () {},
            ),
            brightness: brightness,
          ),
        );
        await tester.pumpAndSettle();
        await binding.takeScreenshot('ux_error_$suffix');
      }
    }
  });

  testWidgets('captures the authenticated shell journeys in every variant',
      (tester) async {
    await binding.convertFlutterSurfaceToImage();
    for (final direction in TextDirection.values) {
      final rtl = direction == TextDirection.rtl;
      final directionSuffix = rtl ? 'rtl' : 'ltr';
      for (final brightness in Brightness.values) {
        final themeSuffix = brightness == Brightness.dark ? 'dark' : 'light';
        final suffix = '${directionSuffix}_$themeSuffix';
        tester.platformDispatcher.platformBrightnessTestValue = brightness;
        try {
          await tester.pumpWidget(
            _shellScope(rtl ? const Locale('ar') : const Locale('en')),
          );
          // Home starts its fixture loads in a post-frame callback. Wait for
          // the actual data, not for every animation in the app to settle.
          for (var attempt = 0; attempt < 50; attempt++) {
            await tester.pump(const Duration(milliseconds: 100));
            final home = find.byType(HomeScreen);
            if (home.evaluate().isEmpty) continue;
            final container = ProviderScope.containerOf(tester.element(home));
            final state = container.read(circleDiscoveryControllerProvider);
            if (!state.isLoading && state.myCircles.length == 2) break;
          }
          expect(find.byType(HomeScreen), findsOneWidget);
          final homeContext = tester.element(find.byType(HomeScreen));
          final container = ProviderScope.containerOf(homeContext);
          expect(
              container
                  .read(circleDiscoveryControllerProvider)
                  .myCircles
                  .length,
              2);
          await tester.pump();
          expect(
            find.text(rtl ? 'أهلاً، كريم' : 'Hello, كريم'),
            findsOneWidget,
          );
          final media = MediaQuery.of(homeContext);
          final view = View.of(homeContext);
          debugPrint(
            'UX_METRICS variant=$suffix locale=${Localizations.localeOf(homeContext)} '
            'theme=${Theme.of(homeContext).brightness.name} '
            'logical=${media.size} physical=${view.physicalSize} '
            'dpr=${view.devicePixelRatio} orientation=${media.orientation.name} '
            'padding=${media.padding} viewPadding=${media.viewPadding} '
            'viewInsets=${media.viewInsets} '
            'text14=${media.textScaler.scale(14)} '
            'text24=${media.textScaler.scale(24)}',
          );
          await binding.takeScreenshot('ux_shell_home_$suffix');
          await _captureHomeActions(
              tester, binding, 'ux_shell_home_actions_$suffix');

          await _openShellDestination(tester, 1);
          await binding.takeScreenshot('ux_shell_circles_$suffix');

          await _openShellDestination(tester, 2);
          await binding.takeScreenshot('ux_shell_chats_$suffix');

          await _openShellDestination(tester, 3);
          expect(Directionality.of(tester.element(find.byType(ProfileScreen))),
              direction);
          await binding.takeScreenshot('ux_shell_profile_$suffix');
        } finally {
          tester.platformDispatcher.clearPlatformBrightnessTestValue();
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }
    }
  });
}
