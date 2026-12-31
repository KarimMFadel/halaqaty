import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/auth/presentation/terms_of_use_screen.dart';

import '../helpers/fake_app_server.dart';
import '../helpers/fake_session_media.dart';

final _progressRow = find.byKey(const Key('openCircleProgress'));

void main() {
  testWidgets(
      'a teacher who started offline gets Circle progress when the connection '
      'returns, without a restart', (tester) async {
    final server = FakeAppServer()..isOffline = true;
    await startApp(tester, server);

    server.isOffline = false;
    await tester.tap(find.byKey(const Key('circleLoadRetry')));
    await tester.pumpAndSettle();
    await openFirstCircle(tester);

    expect(_progressRow, findsOneWidget);
    expect(server.accountReads, 2);
  });

  testWidgets('an open circle gets the row when the app comes back on screen',
      (tester) async {
    final server = FakeAppServer()..accountStatus = 503;
    await startApp(tester, server);
    await openFirstCircle(tester);
    expect(_progressRow, findsNothing);

    server.accountStatus = 200;
    await returnToApp(tester);
    // The page stays as it is while it loads the members, without an animation
    // for pumpAndSettle to wait for.
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(_progressRow, findsOneWidget);
  });

  testWidgets('home keeps the next session when the account is read late',
      (tester) async {
    final server = FakeAppServer()..accountStatus = 503;
    await startApp(tester, server);
    expect(find.byKey(const Key('homeNextSession')), findsOneWidget);

    server.accountStatus = 200;
    await returnToApp(tester);

    expect(find.text('Hello, Ali'), findsOneWidget);
    expect(find.byKey(const Key('homeNextSession')), findsOneWidget);
  });

  // A room that is open but not joined counts too: a new user would rebuild
  // its page, and after the end it would lose the result.
  for (final isJoined in [false, true]) {
    testWidgets(
        'nothing is read inside a ${isJoined ? 'joined' : 'waiting'} room, '
        'and closing it reads once', (tester) async {
      final server = FakeAppServer()..isOffline = true;
      final media = FakeMicrophoneMedia();
      await startApp(tester, server, overrides: [roomOverride(media)]);
      await openRoom(tester);
      if (isJoined) await joinRoom(tester);
      server.isOffline = false;

      await returnToApp(tester);
      expect(server.accountReads, 1);
      expect(media.isConnected, isJoined);

      await leaveRoom(tester, isJoined: isJoined);
      expect(server.accountReads, 2);
      expect(find.text('Hello, Ali'), findsOneWidget);
    });
  }

  testWidgets('a reply that finds a room open waits until the room closes',
      (tester) async {
    final server = FakeAppServer()..isOffline = true;
    final media = FakeMicrophoneMedia();
    await startApp(tester, server, overrides: [roomOverride(media)]);
    server.isOffline = false;
    final reply = server.accountGate = Completer<void>();
    await returnToApp(tester);
    expect(server.accountReads, 2);

    await openRoom(tester);
    await joinRoom(tester);
    reply.complete();
    await tester.pumpAndSettle();
    expect(media.isConnected, isTrue);
    expect(media.disconnections, 0);

    // At once, although the last read was less than 30 seconds ago.
    await leaveRoom(tester, isJoined: true);
    expect(server.accountReads, 3);
    expect(find.text('Hello, Ali'), findsOneWidget);
  });

  testWidgets('an account without the terms is held on them after the reload',
      (tester) async {
    final server = FakeAppServer()
      ..isOffline = true
      ..account['terms_version'] = null;
    await startApp(tester, server);
    expect(find.byType(TermsOfUseScreen), findsNothing);

    server.isOffline = false;
    await returnToApp(tester);

    expect(find.byType(TermsOfUseScreen), findsOneWidget);
  });

  testWidgets('working requests ask for a failing account once in 30 seconds',
      (tester) async {
    final server = FakeAppServer()..accountStatus = 503;
    await startApp(tester, server);
    final atStart = server.accountReads;

    for (var request = 0; request < 5; request++) {
      await sendWorkingRequest(tester, server);
    }
    expect(server.accountReads, atStart);

    // Time alone asks nothing: there is no polling.
    await tester.pump(const Duration(minutes: 5));
    expect(server.accountReads, atStart);

    await sendWorkingRequest(tester, server);
    expect(server.accountReads, atStart + 1);
  });

  testWidgets('a known account is not read again', (tester) async {
    final server = FakeAppServer();
    await startApp(tester, server);

    await sendWorkingRequest(tester, server);
    await returnToApp(tester);

    expect(server.accountReads, 1);
  });
}
