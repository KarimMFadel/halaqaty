import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/app/welcome_screen.dart';
import 'package:halaqaty_mobile/features/home/presentation/home_screen.dart';
import 'package:halaqaty_mobile/features/notifications/application/notification_fcm_controller.dart';
import 'package:halaqaty_mobile/features/profile/application/account_closure_controller.dart';
import 'package:halaqaty_mobile/features/profile/data/profile_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_screen.dart';

import '../helpers/fake_app_server.dart';
import '../helpers/fake_session_media.dart';

final _reason = find.byKey(const Key('signInEnded'));

NotificationFcmController _openedFromNotice() => NotificationFcmController(
      foregroundMessages: const Stream.empty(),
      openTaps: const Stream.empty(),
      initialMessage: () async => const RemoteMessage(data: {
        'notification_id': '11111111-1111-1111-1111-111111111111',
        'type': 'circle_invitation',
      }),
    );

/// Firebase says that the sign-in is over, as after a password reset elsewhere.
void main() {
  for (final (language, phone, text) in [
    ('en', 'ar', 'You have been signed out. Please sign in again.'),
    ('ar', 'en', 'انتهى تسجيل دخولك. سجّل الدخول مرة أخرى.'),
  ]) {
    testWidgets(
        'a live room closes at once, and the reason is in the language of the '
        'person ($language)', (tester) async {
      final server = FakeAppServer()..account['preferred_language'] = language;
      final media = FakeMicrophoneMedia();
      final signIn = FakeSignIn()..securingDevice = Completer<void>();
      await startApp(tester, server,
          signIn: signIn,
          phoneLocale: Locale(phone),
          overrides: [roomOverride(media)]);
      await openRoom(tester);
      await joinRoom(tester);
      await media.setMicrophoneEnabled(true);
      expect(media.isConnected, isTrue);

      signIn.end();
      // Not settled: the device is still being secured.
      for (var frame = 0; frame < 5; frame++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(media.isConnected, isFalse);
      expect(find.byType(SessionRoomScreen), findsNothing);
      expect(find.byType(HomeScreen), findsNothing);

      signIn.securingDevice!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(WelcomeScreen), findsOneWidget);
      expect(find.text(text), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('an open question about leaving the room goes with it',
      (tester) async {
    final media = FakeMicrophoneMedia();
    final signIn = FakeSignIn();
    await startApp(tester, FakeAppServer(),
        signIn: signIn, overrides: [roomOverride(media)]);
    await openRoom(tester);
    await joinRoom(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('leaveQuestion')), findsOneWidget);

    signIn.end();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('leaveQuestion')), findsNothing);
    expect(_reason, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('being offline signs nobody out', (tester) async {
    final server = FakeAppServer()..accountStatus = 503;
    final signIn = FakeSignIn();
    await startApp(tester, server, signIn: signIn);
    server.isOffline = true;
    signIn.tokenError = FirebaseAuthException(code: 'network-request-failed');
    await returnToApp(tester);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('a start without a session drops an old notification',
      (tester) async {
    final notices = _openedFromNotice();
    await startApp(tester, FakeAppServer(), hasSession: false, overrides: [
      notificationFcmControllerProvider.overrideWith((_) => notices),
    ]);
    expect(find.byType(WelcomeScreen), findsOneWidget);
    expect(_reason, findsNothing);
    expect(notices.state.pendingOpen, isNull);
  });

  testWidgets('a start that ends the session drops its notification',
      (tester) async {
    final notices = _openedFromNotice();
    final signIn = FakeSignIn()..securingDevice = Completer<void>();
    unawaited(Future<void>.delayed(
        const Duration(seconds: 1), signIn.securingDevice!.complete));
    await startApp(tester, FakeAppServer()..accountStatus = 401,
        signIn: signIn,
        overrides: [
          notificationFcmControllerProvider.overrideWith((_) => notices),
        ]);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(_reason, findsOneWidget);
    expect(notices.state.pendingOpen, isNull);
  });

  testWidgets('a closed account reads only about the closure', (tester) async {
    final signIn = FakeSignIn();
    await startApp(tester, FakeAppServer(), signIn: signIn);
    ProviderScope.containerOf(tester.element(find.byType(HomeScreen)))
        .read(closedAccountProvider.notifier)
        .state = const ClosedAccount(AccountClosureKind.deactivation);
    signIn.end();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('accountClosedDone')));
    await tester.pumpAndSettle();
    expect(find.byType(WelcomeScreen), findsOneWidget);
    expect(_reason, findsNothing);
  });
}
