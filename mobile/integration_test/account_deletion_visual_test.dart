import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/core/identity/identity_provider.dart';
import 'package:integration_test/integration_test.dart';
import 'package:halaqaty_mobile/app/app_locale_controller.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/auth/presentation/account_return_screen.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_invitation_inbox_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/ownership_request_screen.dart';
import 'package:halaqaty_mobile/features/profile/application/profile_controller.dart';
import 'package:halaqaty_mobile/features/profile/data/profile_api_client.dart';
import 'package:halaqaty_mobile/features/profile/presentation/account_closure_routes.dart';
import 'package:halaqaty_mobile/features/profile/presentation/account_closure_screen.dart';
import 'package:halaqaty_mobile/features/profile/presentation/profile_screen.dart';

import '../test/helpers/account_closure_fakes.dart';
import '../test/helpers/fake_identity.dart';
import '../test/helpers/halaqaty_test_app.dart';
import '../test/helpers/ownership_transfer_fakes.dart';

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
      accountClosureRoute(),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          platformLocaleProvider.overrideWithValue(const Locale('ar')),
          authControllerProvider.overrideWith((_) => ClosureAuthNotifier()),
          identityProvider.overrideWithValue(FakeIdentity()),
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

  Future<void> openCircleScreen(
    WidgetTester tester,
    String path, {
    required bool isRtl,
    required Brightness brightness,
    FakeClosureApi? closure,
    required FakeTransferApi circles,
  }) async {
    await binding.convertFlutterSurfaceToImage();
    final router = GoRouter(initialLocation: path, routes: [
      accountClosureRoute(),
      ownershipRequestRoute(),
      GoRoute(
        path: '/my-invitations',
        builder: (_, __) => const CircleInvitationInboxScreen(),
      ),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          platformLocaleProvider.overrideWithValue(Locale(isRtl ? 'ar' : 'en')),
          authControllerProvider.overrideWith((_) => ClosureAuthNotifier()),
          identityProvider.overrideWithValue(FakeIdentity()),
          profileApiClientProvider
              .overrideWithValue(closure ?? FakeClosureApi()),
          circleApiClientProvider.overrideWithValue(circles),
        ],
        child: HalaqatyTestApp.router(
          brightness: brightness,
          routerConfig: router,
          builder: (_, child) => Directionality(
            textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
            child: child!,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final isRtl in [true, false]) {
    for (final brightness in Brightness.values) {
      final look = '${isRtl ? 'ar' : 'en'}-${brightness.name}';
      String text(String arabic, String english) => isRtl ? arabic : english;
      OwnershipTransfer transfer() => OwnershipTransfer(
            id: 'transfer-1',
            circleId: 'circle-1',
            circleName: text('النور', 'Al-Noor'),
            fromUserId: ownerId,
            fromDisplayName: text('أحمد علي', 'Ahmed Ali'),
            toUserId: 'sara',
            toDisplayName: text('سارة محمود', 'Sara Mahmoud'),
            state: OwnershipTransferState.pending,
            expiresAt: DateTime(2026, 12, 28, 12),
          );
      final huda = ownedCircle(id: 'circle-2', name: text('الهدى', 'Al-Huda'));

      Future<void> tap(WidgetTester tester, String key) async {
        await tester.ensureVisible(find.byKey(Key(key)));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(Key(key)));
        await tester.pumpAndSettle();
      }

      Future<void> capture(WidgetTester tester, String name) async {
        // The test framework paints each tap for a moment.
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();
        await binding.takeScreenshot('transfer-$name-$look');
      }

      testWidgets('captures settling circles ($look)', (tester) async {
        final closure = FakeClosureApi()
          ..status = ownerStatus([
            ownedCircle(name: text('النور', 'Al-Noor'), transfer: transfer()),
            huda,
            ownedCircle(
              id: 'circle-3',
              name: text('الفجر', 'Al-Fajr'),
              hasActiveSession: true,
            ),
          ]);
        final circles = FakeTransferApi(closure: closure)
          ..members = [
            circleMember('sara', text('سارة محمود', 'Sara Mahmoud'),
                CircleRole.supervisor),
            circleMember(
                'omar', text('عمر حسن', 'Omar Hassan'), CircleRole.teacher),
          ];
        await openCircleScreen(tester, accountClosurePath,
            isRtl: isRtl,
            brightness: brightness,
            closure: closure,
            circles: circles);
        await tap(tester, 'closureChoice_deletion');
        await capture(tester, 'settle-list');

        await tap(tester, 'settleHandOver-circle-2');
        await tap(tester, 'settleNewOwner-circle-2');
        await capture(tester, 'choose-owner');
        await tester.tap(find.text(text('سارة محمود', 'Sara Mahmoud')).last);
        await tester.pumpAndSettle();
        await capture(tester, 'ready-to-send');

        await tap(tester, 'settleArchive-circle-3');
        await tester.ensureVisible(find.byKey(const Key('settleContinue')));
        await tester.pumpAndSettle();
        await capture(tester, 'live-and-archive');
      });

      testWidgets('captures a refused close ($look)', (tester) async {
        // The device keyboard would cover the button while it slides.
        tester.testTextInput.register();
        addTearDown(tester.testTextInput.unregister);
        final closure = FakeClosureApi()
          ..status = ownerStatus([huda])
          ..answers.add(refusal(409, 'ERR_CIRCLE_SESSION_ACTIVE'));
        await openCircleScreen(tester, accountClosurePath,
            isRtl: isRtl,
            brightness: brightness,
            closure: closure,
            circles: FakeTransferApi(closure: closure));
        await tap(tester, 'closureChoice_deletion');
        await tap(tester, 'settleArchive-circle-2');
        await tap(tester, 'settleContinue');
        await tester
            .ensureVisible(find.byKey(const Key('closurePasswordField')));
        await tester.enterText(
            find.byKey(const Key('closurePasswordField')), 'secret');
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        await tap(tester, 'closureConfirmButton');
        await tester
            .ensureVisible(find.byKey(const Key('closureReviewCircles')));
        await tester.pumpAndSettle();
        await capture(tester, 'refused-close');
      });

      testWidgets('captures an ownership request ($look)', (tester) async {
        await openCircleScreen(tester, '/my-invitations',
            isRtl: isRtl,
            brightness: brightness,
            circles: FakeTransferApi()..received = [transfer()]);
        await capture(tester, 'inbox');
        await tap(tester, 'ownershipRequest-transfer-1');
        await capture(tester, 'request');
      });
    }
  }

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
