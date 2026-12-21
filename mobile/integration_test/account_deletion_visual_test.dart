import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';
import 'package:halaqaty_mobile/app/app_locale_controller.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/auth/presentation/account_return_screen.dart';
import 'package:halaqaty_mobile/features/profile/application/profile_controller.dart';
import 'package:halaqaty_mobile/features/profile/data/profile_api_client.dart';
import 'package:halaqaty_mobile/features/profile/presentation/account_closure_confirm_screen.dart';
import 'package:halaqaty_mobile/features/profile/presentation/account_closure_screen.dart';
import 'package:halaqaty_mobile/features/profile/presentation/profile_screen.dart';

import '../test/helpers/account_closure_fakes.dart';
import '../test/helpers/halaqaty_test_app.dart';

class _ProfileController extends StateNotifier<ProfileState>
    implements ProfileController {
  _ProfileController() : super(const ProfileState());

  @override
  Future<void> loadProfile() async {
    state = ProfileState(
      profile: ProfileUser(
        id: 'visual-user',
        firebaseUid: 'visual-firebase',
        displayName: 'كريم',
        preferredLanguage: 'ar',
        createdAt: DateTime.utc(2026, 1, 1),
      ),
    );
  }

  @override
  Future<bool> updateProfile({required UpdateProfileRequest request}) async =>
      true;
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('captures the Arabic account settings and closure screens',
      (tester) async {
    await binding.convertFlutterSurfaceToImage();
    final router = GoRouter(initialLocation: '/profile', routes: [
      GoRoute(path: '/profile', builder: (_, __) => const ProfileScreen()),
      GoRoute(
        path: accountClosurePath,
        builder: (_, __) => const AccountClosureScreen(),
        routes: [
          for (final kind in AccountClosureKind.values)
            GoRoute(
              path: kind.name,
              builder: (_, __) => AccountClosureConfirmScreen(kind: kind),
            ),
        ],
      ),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          platformLocaleProvider.overrideWithValue(const Locale('ar')),
          authControllerProvider.overrideWith((_) => ClosureAuthNotifier()),
          firebaseAuthProvider
              .overrideWithValue(FakeFirebaseAuth(FakePasswordUser())),
          profileApiClientProvider.overrideWithValue(
            FakeClosureApi()
              ..status = const AccountClosureStatus(
                isAvailable: true,
                isInLiveSession: false,
                askKeepName: true,
              ),
          ),
          profileControllerProvider.overrideWith((_) => _ProfileController()),
        ],
        child: HalaqatyTestApp.router(
          brightness: Brightness.light,
          routerConfig: router,
          builder: (_, child) => Directionality(
            textDirection: TextDirection.rtl,
            child: child!,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final deleteAction = find.byKey(const Key('deleteAccountTile'));
    await tester.ensureVisible(deleteAction);
    await tester.pumpAndSettle();

    expect(find.text('إيقاف الحساب أو حذفه'), findsOneWidget);
    await binding.takeScreenshot('f001_account_closure_entry_rtl');
    await tester.tap(deleteAction);
    await tester.pumpAndSettle();
    await binding.takeScreenshot('f001_account_closure_choice_rtl');
    await tester.tap(find.byKey(const Key('closureChoice_deletion')));
    await tester.pumpAndSettle();
    expect(find.text('هل يبقى اسمك على سجلات طلابك؟'), findsOneWidget);
    await binding.takeScreenshot('f001_account_closure_delete_rtl');
    await tester.ensureVisible(find.byKey(const Key('closureConfirmButton')));
    await tester.pumpAndSettle();
    await binding.takeScreenshot('f001_account_closure_question_rtl');
  });

  testWidgets('captures the Arabic restore screen', (tester) async {
    await binding.convertFlutterSurfaceToImage();
    final auth = ClosureAuthNotifier()
      ..state = AuthState(
          status: AuthStatus.unauthenticated,
          accountReturn:
              AccountReturn(eraseAfter: DateTime.utc(2027, 1, 19, 7, 30)));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          platformLocaleProvider.overrideWithValue(const Locale('ar')),
          authControllerProvider.overrideWith((_) => auth),
        ],
        child: HalaqatyTestApp(
          brightness: Brightness.light,
          home: const Directionality(
            textDirection: TextDirection.rtl,
            child: AccountReturnScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('حسابك مغلق'), findsOneWidget);
    // The logo is an SVG asset that loads after the first frame.
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 800)));
    await tester.pumpAndSettle();
    await binding.takeScreenshot('f001_account_return_rtl');
  });
}
