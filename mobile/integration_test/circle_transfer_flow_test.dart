import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/core/identity/identity_provider.dart';
import 'package:integration_test/integration_test.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_invitation_inbox_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/ownership_request_screen.dart';
import 'package:halaqaty_mobile/features/profile/data/profile_api_client.dart';
import 'package:halaqaty_mobile/features/profile/presentation/account_closed_screen.dart';
import 'package:halaqaty_mobile/features/profile/presentation/account_closure_routes.dart';
import 'package:halaqaty_mobile/features/profile/presentation/account_closure_screen.dart';

import '../test/helpers/account_closure_fakes.dart';
import '../test/helpers/fake_identity.dart';
import '../test/helpers/floating_menu.dart';
import '../test/helpers/halaqaty_test_app.dart';
import '../test/helpers/ownership_transfer_fakes.dart';

const _inboxPath = '/my-invitations';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> open(WidgetTester tester, String path, FakeClosureApi closure,
      FakeTransferApi circles) async {
    final router = GoRouter(initialLocation: path, routes: [
      accountClosureRoute(),
      ownershipRequestRoute(),
      GoRoute(
        path: accountClosedPath,
        builder: (_, __) => const AccountClosedScreen(),
      ),
      GoRoute(
        path: _inboxPath,
        builder: (_, __) => const CircleInvitationInboxScreen(),
      ),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authControllerProvider.overrideWith((_) => ClosureAuthNotifier()),
        identityProvider.overrideWithValue(FakeIdentity()),
        profileApiClientProvider.overrideWithValue(closure),
        circleApiClientProvider.overrideWithValue(circles),
      ],
      child: HalaqatyTestApp.router(routerConfig: router),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Key key) async {
    await tester.ensureVisible(find.byKey(key));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(key));
    await tester.pumpAndSettle();
  }

  testWidgets('an owner asks for one circle, archives the other, and closes',
      (tester) async {
    final closure = FakeClosureApi()
      ..status = ownerStatus(
          [ownedCircle(), ownedCircle(id: 'circle-2', name: 'Al-Huda')]);
    final circles = FakeTransferApi(closure: closure);
    await open(tester, accountClosurePath, closure, circles);

    await tap(tester, const Key('closureChoice_deletion'));
    await tap(tester, const Key('settleHandOver-circle-1'));
    await chooseInMenu(tester, 'New owner', 'Sara');
    await tap(tester, const Key('settleSend-circle-1'));
    expect(circles.writes, ['send circle-1 sara']);

    // Sara accepts while the owner is away.
    closure.status =
        ownerStatus([ownedCircle(id: 'circle-2', name: 'Al-Huda')]);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, const Key('closureChoice_deletion'));
    await tap(tester, const Key('settleArchive-circle-2'));
    await tap(tester, const Key('settleContinue'));
    await tester.ensureVisible(find.byKey(const Key('closurePasswordField')));
    await tester.enterText(
        find.byKey(const Key('closurePasswordField')), 'secret');
    await tap(tester, const Key('closureConfirmButton'));

    expect(closure.requests.single.archiveCircleIds, ['circle-2']);
  });

  testWidgets('a supervisor opens a request from the inbox and accepts it',
      (tester) async {
    final circles = FakeTransferApi()..received = [ownershipTransfer()];
    await open(tester, _inboxPath, FakeClosureApi(), circles);

    await tap(tester, const Key('ownershipRequest-transfer-1'));
    await tap(tester, const Key('ownershipAccept'));

    expect(circles.writes, ['accept transfer-1']);
    expect(find.byKey(const Key('ownershipAccept')), findsNothing);
  });
}
