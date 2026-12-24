import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/moderation_routes.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/moderation_tiles.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/warning_opener.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/warnings_screen.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_presence.dart';

import '../../helpers/fake_moderation_server.dart';
import '../../helpers/halaqaty_test_app.dart';

final _back = find.byKey(const Key('progressBack'));

void main() {
  /// The app's tabs, with [isStaff]'s profile entries on them.
  Future<GoRouter> pumpHome(WidgetTester tester, FakeModerationServer server,
      {bool isStaff = false, bool rtl = true, bool isInRoom = false}) async {
    final router = GoRouter(initialLocation: '/home', routes: [
      GoRoute(
        path: '/home',
        builder: (_, __) => WarningOpener(
            child: Scaffold(body: ModerationTiles(isStaff: isStaff))),
      ),
      ...moderationRoutes(),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        ...moderationOverrides(server),
        if (isInRoom) isInLiveRoomProvider.overrideWithValue(() => true),
      ],
      child: HalaqatyTestApp.router(
        routerConfig: router,
        builder: (_, child) => Directionality(
            textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
            child: child!),
      ),
    ));
    return router;
  }

  testWidgets('an unconfirmed warning opens by itself once', (tester) async {
    await pumpHome(tester, FakeModerationServer(warnings: [warningJson('w1')]));
    await tester.pumpAndSettle();
    expect(find.byType(WarningsScreen), findsOneWidget);
    await tapInView(tester, _back);
    expect(find.byType(WarningsScreen), findsNothing);

    await tapInView(tester, find.byKey(const Key('profileWarningsEntry')));
    expect(find.byType(WarningsScreen), findsOneWidget);
  });

  testWidgets('a confirmed warning stays closed but reachable', (tester) async {
    await pumpHome(
        tester,
        FakeModerationServer(warnings: [
          warningJson('w1', acknowledgedAt: '2026-12-02T08:00:00Z')
        ]),
        rtl: false);
    await tester.pumpAndSettle();
    expect(find.byType(WarningsScreen), findsNothing);
    expect(find.text('Warning on your account'), findsOneWidget);
  });

  testWidgets('waits while a page covers the app, such as a live room',
      (tester) async {
    final answer = Completer<Object?>();
    final server = FakeModerationServer(warnings: [warningJson('w1')])
      ..onCall = (_) => answer.future;
    await pumpHome(tester, server);
    await tester.pump();
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(navigator.push(MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('room')))));
    await tester.pumpAndSettle();
    answer.complete(null);
    await tester.pumpAndSettle();
    expect(find.text('room'), findsOneWidget);
    expect(find.byType(WarningsScreen, skipOffstage: false), findsNothing);

    navigator.pop();
    await tester.pumpAndSettle();
    expect(find.byType(WarningsScreen), findsOneWidget);
  });

  testWidgets('never opens during a live room', (tester) async {
    await pumpHome(tester, FakeModerationServer(warnings: [warningJson('w1')]),
        isInRoom: true);
    await tester.pumpAndSettle();
    expect(find.byType(WarningsScreen), findsNothing);
  });

  testWidgets('a notice that opened the page counts as shown', (tester) async {
    final router = await pumpHome(
        tester, FakeModerationServer(warnings: [warningJson('w1')]));
    unawaited(router.push(myWarningsPath));
    await tester.pumpAndSettle();
    await tapInView(tester, _back);
    expect(find.byType(WarningsScreen), findsNothing);
  });

  testWidgets('a failed check is repeated when the app comes back',
      (tester) async {
    final server = FakeModerationServer(warnings: [warningJson('w1')])
      ..onCall = (_) => throw Exception('offline');
    await pumpHome(tester, server);
    await tester.pumpAndSettle();
    expect(find.byType(WarningsScreen), findsNothing);
    server.onCall = null;
    await leaveAndReturn(tester);
    expect(find.byType(WarningsScreen), findsOneWidget);
  });

  testWidgets('a warning sent in the background opens on return, once',
      (tester) async {
    final server = FakeModerationServer(warnings: [warningJson('w1')]);
    await pumpHome(tester, server);
    await tester.pumpAndSettle();
    await tapInView(tester, _back);
    await leaveAndReturn(tester);
    expect(find.byType(WarningsScreen), findsNothing);

    server.warnings.insert(0, warningJson('w2'));
    await leaveAndReturn(tester);
    expect(find.byKey(const Key('warning-w2')), findsOneWidget);
    await tapInView(tester, _back);
    await leaveAndReturn(tester);
    expect(find.byType(WarningsScreen), findsNothing);
  });

  for (final isStaff in [true, false]) {
    testWidgets('Reports is offered only to app staff (isStaff: $isStaff)',
        (tester) async {
      await pumpHome(tester, FakeModerationServer(), isStaff: isStaff);
      await tester.pumpAndSettle();
      expect(find.text('البلاغات'), isStaff ? findsOneWidget : findsNothing);
      expect(find.byKey(const Key('profileWarningsEntry')), findsNothing);
    });
  }
}
