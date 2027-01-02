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
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_detail_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_invitation_inbox_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/ownership_request_screen.dart';

import '../../helpers/account_closure_fakes.dart';
import '../../helpers/fake_identity.dart';
import '../../helpers/ownership_transfer_fakes.dart';
import '../../helpers/small_phone.dart';

const _card = Key('ownershipRequest-transfer-1');
const _accept = Key('ownershipAccept');
const _decline = Key('ownershipDecline');

void main() {
  late FakeTransferApi api;

  setUp(() => api = FakeTransferApi()..received = [ownershipTransfer()]);

  Future<void> open(
    WidgetTester tester, {
    String location = '/my-invitations',
    TransitionBuilder? builder,
    ThemeData? theme,
  }) async {
    final router = GoRouter(initialLocation: location, routes: [
      GoRoute(
        path: '/my-invitations',
        builder: (_, __) => const CircleInvitationInboxScreen(),
      ),
      ownershipRequestRoute(),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authControllerProvider.overrideWith((_) {
          final auth = ClosureAuthNotifier();
          return auth
            ..state = auth.state.copyWith(
              user: BackendUser(
                termsVersion: currentTermsVersion,
                id: 'sara',
                firebaseUid: 'firebase-sara',
                preferredLanguage: 'ar',
                createdAt: DateTime(2026),
              ),
            );
        }),
        identityProvider.overrideWithValue(FakeIdentity()),
        circleApiClientProvider.overrideWithValue(api),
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

  Future<void> tapPush(WidgetTester tester) async {
    openTransferNotice(tester.element(find.byType(CircleInvitationInboxScreen)),
        'ownership_transfer_requested');
    await tester.pumpAndSettle();
  }

  testWidgets('the inbox shows the request and opens it', (tester) async {
    await open(tester);
    expect(find.text('No pending invitations'), findsNothing);
    expect(
        find.descendant(
            of: find.byKey(_card), matching: find.textContaining('Al-Noor')),
        findsOneWidget);
    await tap(tester, _card);
    expect(find.byType(OwnershipRequestScreen), findsOneWidget);
  });

  testWidgets('an inbox that cannot load the requests says so', (tester) async {
    api.receivedError = connectionFailure(DioExceptionType.connectionError);
    await open(tester);
    expect(find.text('No pending invitations'), findsNothing);
    api.receivedError = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.byKey(_card), findsOneWidget);
  });

  testWidgets('both effects and the last day are stated before accepting',
      (tester) async {
    await open(tester, location: ownershipRequestPath('transfer-1'));
    expect(find.textContaining('to become the owner of'), findsOneWidget);
    expect(find.textContaining('December 28'), findsOneWidget);
    expect(find.textContaining('responsible for it at once'), findsOneWidget);
    expect(find.text('Your role changes from supervisor to teacher.'),
        findsOneWidget);
    expect(
        find.textContaining('stays a teacher in the circle'), findsOneWidget);
    expect(find.textContaining(RegExp('clos|delet', caseSensitive: false)),
        findsNothing,
        reason: 'it does not say why the owner asks');
    expect(api.writes, isEmpty);
  });

  testWidgets('a teacher is told that their role stays', (tester) async {
    api.members = [circleMember('sara', 'Sara', CircleRole.teacher)];
    await open(tester, location: ownershipRequestPath('transfer-1'));
    expect(find.text('You stay a teacher.'), findsOneWidget);
    expect(find.textContaining('Your role changes'), findsNothing);
  });

  testWidgets('accepting takes one tap and leads to the circle',
      (tester) async {
    await open(tester, location: ownershipRequestPath('transfer-1'));
    await tap(tester, _accept);
    expect(api.writes, ['accept transfer-1']);
    expect(find.textContaining('You now own'), findsOneWidget);
    await tester.tap(find.text('Open circle'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(CircleDetailScreen), findsOneWidget);
  });

  testWidgets('declining changes nothing and Back leaves', (tester) async {
    await open(tester);
    await tap(tester, _card);
    await tap(tester, _decline);
    expect(api.writes, ['refuse transfer-1']);
    expect(
        find.textContaining('Nothing changed in the circle'), findsOneWidget);
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(find.text('No pending invitations'), findsOneWidget);
  });

  testWidgets('a push over an open inbox loads the new request',
      (tester) async {
    api.received = [];
    await open(tester);
    api.received = [ownershipTransfer()];
    await tapPush(tester);
    expect(find.text('This request is no longer available.'), findsNothing);
    expect(find.byKey(_accept), findsOneWidget);
  });

  testWidgets('the role effect uses my role now, not one loaded earlier',
      (tester) async {
    await open(tester);
    final container = ProviderScope.containerOf(
        tester.element(find.byType(CircleInvitationInboxScreen)));
    await container.read(circleMembersProvider('circle-1').future);
    api.members = [circleMember('sara', 'Sara', CircleRole.teacher)];
    await tapPush(tester);
    expect(find.text('You stay a teacher.'), findsOneWidget);
    expect(find.textContaining('Your role changes'), findsNothing);
  });

  testWidgets('a request that is gone says so', (tester) async {
    api.received = [];
    await open(tester, location: ownershipRequestPath('transfer-1'));
    expect(find.text('This request is no longer available.'), findsOneWidget);
    expect(find.byKey(_accept), findsNothing);
  });

  for (final status in [404, 409]) {
    testWidgets('a request withdrawn while reading is gone ($status)',
        (tester) async {
      api.answers.add(refusal(status, 'ERR'));
      await open(tester, location: ownershipRequestPath('transfer-1'));
      await tap(tester, _accept);
      expect(find.text('This request is no longer available.'), findsOneWidget);
    });
  }

  testWidgets('a failed answer can be tried again', (tester) async {
    api.answers.add(refusal(503, 'ERR_SERVICE_UNAVAILABLE'));
    await open(tester, location: ownershipRequestPath('transfer-1'));
    await tap(tester, _accept);
    expect(find.textContaining('Nothing changed. Try again'), findsOneWidget);
    await tap(tester, _accept);
    expect(find.textContaining('You now own'), findsOneWidget);
  });

  testWidgets('while answering, both answers are off', (tester) async {
    api.hold = Completer<void>();
    await open(tester, location: ownershipRequestPath('transfer-1'));
    await tester.ensureVisible(find.byKey(_accept));
    await tester.tap(find.byKey(_accept));
    await tester.pump();
    for (final key in [_accept, _decline]) {
      expect(
          tester.widget<ButtonStyleButton>(find.byKey(key)).enabled, isFalse);
    }
    api.hold!.complete();
    await tester.pumpAndSettle();
    expect(api.writes, ['accept transfer-1']);
  });

  testWidgets('without a connection the answers wait for retry',
      (tester) async {
    api.membersError = connectionFailure(DioExceptionType.connectionError);
    await open(tester, location: ownershipRequestPath('transfer-1'));
    expect(find.byKey(_accept), findsNothing);
    api.membersError = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.byKey(_accept), findsOneWidget);
  });

  for (final direction in TextDirection.values) {
    for (final theme in [halaqatyLightTheme(), halaqatyDarkTheme()]) {
      testWidgets(
          'fits 320dp at 200% text (${direction.name}, ${theme.brightness.name})',
          (tester) async {
        await useSmallPhone(tester);
        await open(tester, builder: largeText(direction), theme: theme);
        await expectReachable(tester, find.byKey(_card));
        await tap(tester, _card);
        await expectReachable(tester, find.byKey(_decline));
        await tapReachable(tester, find.byKey(_accept));
        expect(find.byType(OwnershipRequestScreen), findsOneWidget);
      });
    }
  }
}
