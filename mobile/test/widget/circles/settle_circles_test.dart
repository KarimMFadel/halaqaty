import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/core/identity/identity_provider.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';
import 'package:halaqaty_mobile/features/circles/application/settle_circles_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/circles/presentation/settle_circles_screen.dart';
import 'package:halaqaty_mobile/features/profile/data/profile_api_client.dart';
import 'package:halaqaty_mobile/features/profile/presentation/account_closed_screen.dart';
import 'package:halaqaty_mobile/features/profile/presentation/account_closure_confirm_screen.dart';
import 'package:halaqaty_mobile/features/profile/presentation/account_closure_routes.dart';
import 'package:halaqaty_mobile/features/profile/presentation/account_closure_screen.dart';

import '../../helpers/account_closure_fakes.dart';
import '../../helpers/fake_identity.dart';
import '../../helpers/floating_menu.dart';
import '../../helpers/ownership_transfer_fakes.dart';
import '../../helpers/small_phone.dart';

const _choose = Key('closureChoice_deletion');
const _continue = Key('settleContinue');
Key _handOver([String id = 'circle-1']) => Key('settleHandOver-$id');
Key _archive([String id = 'circle-1']) => Key('settleArchive-$id');
Key _newOwner([String id = 'circle-1']) => Key('settleNewOwner-$id');
Key _send([String id = 'circle-1']) => Key('settleSend-$id');
Key _cancel([String id = 'circle-1']) => Key('settleCancel-$id');

void main() {
  late FakeClosureApi closure;
  late FakeTransferApi circles;
  late ClosureAuthNotifier auth;

  ClosureAuthNotifier signedInOwner() {
    final auth = ClosureAuthNotifier();
    return auth..state = auth.state.copyWith(user: _owner);
  }

  setUp(() {
    closure = FakeClosureApi()..status = ownerStatus([ownedCircle()]);
    circles = FakeTransferApi(closure: closure);
    auth = signedInOwner();
  });

  Future<void> open(
    WidgetTester tester, {
    TransitionBuilder? builder,
    ThemeData? theme,
  }) async {
    final router = GoRouter(initialLocation: accountClosurePath, routes: [
      accountClosureRoute(),
      GoRoute(
        path: accountClosedPath,
        builder: (_, __) => const AccountClosedScreen(),
      ),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authControllerProvider.overrideWith((_) => auth),
        identityProvider.overrideWithValue(FakeIdentity()),
        profileApiClientProvider.overrideWithValue(closure),
        circleApiClientProvider.overrideWithValue(circles),
      ],
      child: MaterialApp.router(
        theme: theme ?? halaqatyLightTheme(),
        builder: builder ??
            (_, child) =>
                Directionality(textDirection: TextDirection.ltr, child: child!),
        routerConfig: router,
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Key key) async {
    await tester.ensureVisible(find.byKey(key));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(key));
    await tester.pumpAndSettle();
  }

  Future<void> settle(WidgetTester tester) async {
    await open(tester);
    await tap(tester, _choose);
    expect(find.byType(SettleCirclesScreen), findsOneWidget);
  }

  Future<void> pick(WidgetTester tester, String name) async {
    await tap(tester, _handOver());
    await tap(tester, _newOwner());
    await tester.tap(_menuText(name));
    await tester.pumpAndSettle();
  }

  bool isEnabled(WidgetTester tester, Key key) =>
      tester.widget<ButtonStyleButton>(find.byKey(key)).enabled;

  Future<void> confirm(WidgetTester tester) async {
    await tester.ensureVisible(find.byKey(const Key('closurePasswordField')));
    await tester.enterText(
        find.byKey(const Key('closurePasswordField')), 'secret');
    await tester.pumpAndSettle();
    await tap(tester, const Key('closureConfirmButton'));
  }

  testWidgets('a person who owns no circle skips this screen', (tester) async {
    closure.status = ownerStatus(const []);
    await open(tester);
    await tap(tester, _choose);
    expect(find.byType(AccountClosureConfirmScreen), findsOneWidget);
    expect(find.byType(SettleCirclesScreen), findsNothing);
  });

  testWidgets('every circle must be marked before the account can close',
      (tester) async {
    closure.status = ownerStatus(
        [ownedCircle(), ownedCircle(id: 'circle-2', name: 'Al-Huda')]);
    await settle(tester);
    expect(find.text('Circles still to settle: 2'), findsOneWidget);

    await tap(tester, _archive());
    expect(find.textContaining('its members are notified'), findsOneWidget);
    expect(find.text('Circles still to settle: 1'), findsOneWidget);
    expect(isEnabled(tester, _continue), isFalse);

    await tap(tester, _archive('circle-2'));
    expect(find.textContaining('Circles still to settle'), findsNothing);
    await tap(tester, _continue);

    expect(find.text('Circles that will be archived'), findsOneWidget);
    expect(find.textContaining('Al-Noor'), findsOneWidget);
    expect(find.textContaining('Al-Huda'), findsOneWidget);
    expect(circles.writes, isEmpty, reason: 'nothing is archived yet');
    await confirm(tester);
    expect(closure.requests.single.archiveCircleIds, ['circle-1', 'circle-2']);
    expect(find.byType(AccountClosedScreen), findsOneWidget);
  });

  testWidgets('a request goes to the chosen teacher or supervisor',
      (tester) async {
    await settle(tester);
    await tap(tester, _handOver());
    expect(isEnabled(tester, _send()), isFalse);

    await tap(tester, _newOwner());
    expect(_menuText('Omar'), findsOneWidget);
    expect(_menuText('Teacher'), findsOneWidget);
    expect(_menuText('Supervisor'), findsOneWidget);
    expect(_menuText('Maryam'), findsNothing, reason: 'a student');
    expect(_menuText('Ahmed Ali'), findsNothing, reason: 'the owner');
    await tester.tap(_menuText('Sara'));
    await tester.pumpAndSettle();
    expect(circles.writes, isEmpty, reason: 'choosing sends nothing');

    await tap(tester, _send());
    expect(circles.writes, ['send circle-1 sara']);
    expect(find.textContaining('Sara'), findsOneWidget);
    expect(find.textContaining('December 28'), findsOneWidget);
    expect(find.textContaining('come back later'), findsOneWidget);
    expect(find.byKey(_archive()), findsNothing);
    expect(isEnabled(tester, _continue), isFalse);

    await tap(tester, _cancel());
    expect(circles.writes.last, 'cancel circle-1');
    expect(find.byKey(_archive()), findsOneWidget);
  });

  testWidgets('without another teacher or supervisor only archiving is offered',
      (tester) async {
    circles.members = [
      circleMember(ownerId, 'Ahmed Ali', CircleRole.teacher),
      circleMember('maryam', 'Maryam', CircleRole.student),
    ];
    await settle(tester);
    expect(
        find.textContaining('no other teacher or supervisor'), findsOneWidget);
    expect(find.byKey(_handOver()), findsNothing);
    expect(find.byKey(_archive()), findsOneWidget);
  });

  testWidgets('people who fail to load can be loaded again', (tester) async {
    circles.membersError = connectionFailure(DioExceptionType.connectionError);
    await settle(tester);
    await tap(tester, _handOver());
    expect(find.byKey(_newOwner()), findsNothing);
    circles.membersError = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.byKey(_newOwner()), findsOneWidget);
  });

  for (final (state, message) in [
    (OwnershipTransferState.refused, 'The request was declined.'),
    (OwnershipTransferState.expired, 'expired without an answer'),
    (OwnershipTransferState.unavailable, 'no longer possible'),
  ]) {
    testWidgets('after a ${state.name} request the owner chooses again',
        (tester) async {
      closure.status =
          ownerStatus([ownedCircle(transfer: ownershipTransfer(state: state))]);
      await settle(tester);
      expect(find.textContaining(message), findsOneWidget);
      expect(find.textContaining('Sara'), findsNothing,
          reason: 'nothing about the other person');
      await tap(tester, _archive());
      expect(isEnabled(tester, _continue), isTrue);
    });
  }

  testWidgets('a push about the answer replaces what was still waiting',
      (tester) async {
    closure.status = ownerStatus([ownedCircle(transfer: ownershipTransfer())]);
    await settle(tester);
    expect(find.textContaining('Waiting for'), findsOneWidget);

    closure.status = ownerStatus([
      ownedCircle(
          transfer: ownershipTransfer(state: OwnershipTransferState.refused))
    ]);
    openTransferNotice(tester.element(find.byType(SettleCirclesScreen)),
        'ownership_transfer_decided');
    await tester.pumpAndSettle();
    await tap(tester, _choose);

    expect(find.textContaining('Waiting for'), findsNothing);
    expect(find.textContaining('declined'), findsOneWidget);
  });

  testWidgets('a live session is a warning with a way to it', (tester) async {
    closure.status = ownerStatus([ownedCircle(hasActiveSession: true)]);
    await settle(tester);
    expect(
        find.textContaining('This circle has a live session'), findsOneWidget);
    expect(find.text('Go to session'), findsOneWidget);
  });

  testWidgets('a refused request stays in its card and reads the list again',
      (tester) async {
    await settle(tester);
    await pick(tester, 'Sara');
    circles.answers.add(refusal(422, 'ERR_VALIDATION'));
    closure.status = ownerStatus(
        [ownedCircle(), ownedCircle(id: 'circle-2', name: 'Al-Huda')]);
    await tap(tester, _send());
    expect(find.textContaining('Nothing changed. Try again'), findsOneWidget);
    expect(find.text('Al-Huda'), findsOneWidget);
    expect(find.byKey(_cancel()), findsNothing);
  });

  testWidgets('while sending, the card is locked and sends once',
      (tester) async {
    circles.hold = Completer<void>();
    await settle(tester);
    await pick(tester, 'Omar');
    await tester.ensureVisible(find.byKey(_send()));
    await tester.tap(find.byKey(_send()));
    await tester.pump();
    expect(isEnabled(tester, _send()), isFalse);
    expect(
        tester
            .widget<RadioListTile<CircleOutcome>>(find.byKey(_archive()))
            .enabled,
        isFalse);
    circles.hold!.complete();
    await tester.pumpAndSettle();
    expect(circles.writes, ['send circle-1 omar']);
  });

  testWidgets('without a connection the choices are off until retry',
      (tester) async {
    await settle(tester);
    await pick(tester, 'Sara');
    circles.answers.add(connectionFailure(DioExceptionType.connectionError));
    closure.statusError = connectionFailure(DioExceptionType.connectionError);
    await tap(tester, _send());
    expect(
        tester
            .widget<RadioListTile<CircleOutcome>>(find.byKey(_archive()))
            .enabled,
        isFalse);
    closure.statusError = null;
    await tester.ensureVisible(find.text('Retry'));
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    await tap(tester, _archive());
    expect(isEnabled(tester, _continue), isTrue);
  });

  testWidgets('archive marks last only while the closure screens are open',
      (tester) async {
    await settle(tester);
    await tap(tester, _archive());
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, _choose);
    expect(isEnabled(tester, _continue), isTrue);

    await tester.pumpWidget(const SizedBox());
    auth = signedInOwner();
    await settle(tester);
    expect(isEnabled(tester, _continue), isFalse);
  });

  testWidgets('when the last circle is accepted, the flow continues',
      (tester) async {
    closure.status = ownerStatus([ownedCircle(transfer: ownershipTransfer())]);
    await settle(tester);
    circles.answers.add(refusal(404, 'ERR_NOT_FOUND'));
    closure.status = ownerStatus(const []);
    await tap(tester, _cancel());
    expect(find.byType(AccountClosureConfirmScreen), findsOneWidget);
    await confirm(tester);
    expect(closure.requests.single.archiveCircleIds, isEmpty);
  });

  for (final (code, message) in [
    ('ERR_CIRCLE_SESSION_ACTIVE', 'One of your circles has a live session'),
    ('ERR_CIRCLES_UNSETTLED', 'Your circles changed'),
  ]) {
    testWidgets('$code leads back to the current list', (tester) async {
      closure.answers.add(refusal(409, code));
      await settle(tester);
      await tap(tester, _archive());
      await tap(tester, _continue);
      closure.status = ownerStatus([
        ownedCircle(hasActiveSession: true),
        ownedCircle(id: 'circle-2', name: 'Al-Huda'),
      ]);
      await confirm(tester);
      expect(find.textContaining(message), findsOneWidget);
      expect(auth.ended, isEmpty);

      await tap(tester, const Key('closureReviewCircles'));
      expect(find.byType(AccountClosureConfirmScreen), findsNothing);
      expect(find.text('Al-Huda'), findsOneWidget);
      expect(find.textContaining('This circle has a live session'),
          findsOneWidget);
    });
  }

  testWidgets('a circle that appears later is settled from the confirm screen',
      (tester) async {
    closure.status = ownerStatus(const []);
    closure.answers.add(refusal(409, 'ERR_CIRCLES_UNSETTLED'));
    await open(tester);
    await tap(tester, _choose);
    closure.status = ownerStatus([ownedCircle()]);
    await confirm(tester);
    await tap(tester, const Key('closureReviewCircles'));
    expect(find.byType(SettleCirclesScreen), findsOneWidget);
  });

  testWidgets('each control names its circle for a screen reader',
      (tester) async {
    final semantics = tester.ensureSemantics();
    closure.status = ownerStatus([ownedCircle(transfer: ownershipTransfer())]);
    await settle(tester);
    expect(find.bySemanticsLabel(RegExp('Cancel request, .*Al-Noor')),
        findsOneWidget);
    semantics.dispose();
  });

  for (final direction in TextDirection.values) {
    for (final theme in [halaqatyLightTheme(), halaqatyDarkTheme()]) {
      testWidgets(
          'fits 320dp at 200% text (${direction.name}, ${theme.brightness.name})',
          (tester) async {
        await useSmallPhone(tester);
        closure.status = ownerStatus([
          ownedCircle(hasActiveSession: true),
          ownedCircle(
              id: 'circle-2',
              name: 'Al-Huda',
              transfer: ownershipTransfer(circleId: 'circle-2')),
        ]);
        await open(tester, builder: largeText(direction), theme: theme);
        await tap(tester, _choose);
        await pick(tester, 'Sara');
        await expectReachable(tester, find.byKey(_send()));
        await expectReachable(tester, find.byKey(_cancel('circle-2')));
        await expectReachable(tester, find.byKey(_continue));
      });
    }
  }
}

final _owner = BackendUser(
  termsVersion: currentTermsVersion,
  id: ownerId,
  firebaseUid: 'firebase-owner',
  preferredLanguage: 'ar',
  createdAt: DateTime(2026),
);

Finder _menuText(String text) =>
    find.descendant(of: openMenu, matching: find.text(text));
