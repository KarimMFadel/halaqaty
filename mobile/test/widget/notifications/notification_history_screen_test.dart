import 'package:flutter/material.dart';
import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/core/localized_dates.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/notifications/application/notification_history_controller.dart';
import 'package:halaqaty_mobile/features/notifications/data/notification_repository.dart';
import 'package:halaqaty_mobile/features/notifications/domain/notification_models.dart';
import 'package:halaqaty_mobile/features/notifications/presentation/notification_bell.dart';
import 'package:halaqaty_mobile/features/notifications/presentation/notification_history_screen.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_presence.dart';

import '../../helpers/small_phone.dart';
import '../../helpers/stub_auth_notifier.dart';

NotificationItem _item({
  required String id,
  required String type,
  bool isRead = false,
  NotificationSourceRef source =
      const NotificationSourceRef(type: 'session', id: 'session-1'),
}) =>
    NotificationItem(
      id: id,
      type: type,
      // Server copy: the generic fallback; the Arabic-first resolver users
      // never sees these unless the type is unknown.
      title: 'server title $id',
      body: 'server body $id',
      source: source,
      createdAt: DateTime.utc(2026, 10, 25, 18, 30),
      isRead: isRead,
    );

/// Seeded hub controller: records load/loadMore calls, no network, no
/// realtime (test-boundary fake per test-guard: this is an application
/// controller seam, not a freezed data class).
class _SeededHubController extends NotificationHistoryController {
  _SeededHubController(NotificationHistoryState seed)
      : _seedLoadCalls = 0,
        _loadMoreCalls = 0,
        super(
          repository: _ThrowingRepository(),
          credentials: _ThrowingCredentials(),
          connectRealtime: (_) =>
              const Stream<NotificationRealtimeEvent>.empty(),
        ) {
    state = seed;
  }

  int _seedLoadCalls;
  int _loadMoreCalls;
  int markAllCalls = 0;
  bool markReadSucceeds = true;
  bool recoverOnLoad = false;
  Completer<bool>? markReadBarrier;
  final markedReadIds = <String>[];

  @override
  Future<void> markAllRead() async {
    markAllCalls++;
  }

  @override
  Future<bool> markRead(String notificationId) async {
    markedReadIds.add(notificationId);
    if (markReadBarrier != null) return markReadBarrier!.future;
    return markReadSucceeds;
  }

  int get loadCalls => _seedLoadCalls;
  int get loadMoreCalls => _loadMoreCalls;

  @override
  Future<void> load() async {
    _seedLoadCalls++;
    if (recoverOnLoad) {
      state = state.copyWith(
        status: NotificationHistoryStatus.ready,
        clearFailure: true,
      );
    }
  }

  @override
  Future<void> loadMore() async {
    _loadMoreCalls++;
  }
}

class _ThrowingRepository implements NotificationRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('seeded hub never calls the repository');
}

class _ThrowingCredentials implements NotificationCredentialsSource {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('seeded hub never loads credentials');
}

NotificationHistoryState _seed({
  List<NotificationItem>? items,
  String? nextCursor,
  int? unreadCount,
  NotificationHistoryStatus status = NotificationHistoryStatus.ready,
  NotificationHistoryFailure? failure,
}) =>
    NotificationHistoryState(
      items: items ?? const [],
      nextCursor: nextCursor,
      unreadCount: unreadCount,
      status: status,
      failure: failure,
    );

/// Pumps the history screen inside the RTL app direction with the seeded
/// hub provider override.
Future<void> _pumpScreen(
  WidgetTester tester,
  _SeededHubController hub, {
  ThemeData? theme,
  TextDirection direction = TextDirection.rtl,
  TransitionBuilder? builder,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authControllerProvider.overrideWith((_) => StubAuthNotifier(
            initialState: const AuthState(
                status: AuthStatus.authenticated, sessionId: 'account-a'))),
        notificationHistoryControllerProvider.overrideWith((ref) => hub),
      ],
      child: MaterialApp(
        theme: theme,
        builder: builder ??
            (context, child) =>
                Directionality(textDirection: direction, child: child!),
        home: NotificationHistoryScreen(),
      ),
    ),
  );
  // initState reconciliation lands post-frame.
  await tester.pump();
  await tester.pump();
}

Future<void> _pumpBellWithRouter(
  WidgetTester tester,
  NotificationHistoryState seed,
) async {
  final router = GoRouter(
    initialLocation: '/home',
    routes: [
      GoRoute(
        path: '/home',
        builder: (context, state) =>
            Scaffold(appBar: AppBar(actions: [const NotificationBell()])),
      ),
      GoRoute(
        path: '/notifications',
        builder: (context, state) => const Scaffold(
          body: Center(child: FlutterLogo(key: Key('NC-SCREEN'))),
        ),
      ),
    ],
  );
  final hub = _SeededHubController(seed);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        notificationHistoryControllerProvider.overrideWith((ref) => hub),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final result in [true, false]) {
    testWidgets('pending mark-read does not interrupt settings ($result)',
        (tester) async {
      final hub = _SeededHubController(_seed(
          items: [_item(id: 'invitation-1', type: 'circle_invitation')],
          unreadCount: 1))
        ..markReadBarrier = Completer<bool>();
      final router = GoRouter(initialLocation: '/notifications', routes: [
        GoRoute(
            path: '/notifications',
            builder: (_, __) => const NotificationHistoryScreen()),
        GoRoute(
            path: '/notification-settings',
            builder: (_, __) => const Scaffold(key: Key('settingsRoute'))),
        GoRoute(
            path: '/my-invitations',
            builder: (_, __) => const Scaffold(key: Key('myInvitationsRoute'))),
      ]);
      await tester.pumpWidget(ProviderScope(overrides: [
        notificationHistoryControllerProvider.overrideWith((_) => hub),
        authControllerProvider.overrideWith((_) => StubAuthNotifier(
            initialState: const AuthState(
                status: AuthStatus.authenticated, sessionId: 'account-a'))),
      ], child: MaterialApp.router(routerConfig: router)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('notificationItem-invitation-1')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('notificationSettingsButton')));
      await tester.pumpAndSettle();
      hub.markReadBarrier!.complete(result);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('settingsRoute')), findsOneWidget);
      expect(find.byKey(const Key('myInvitationsRoute')), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });
  }
  testWidgets(
      'duplicate pending mark-read is blocked and failure permits retry',
      (tester) async {
    final hub = _SeededHubController(_seed(
        items: [_item(id: 'invitation-1', type: 'circle_invitation')],
        unreadCount: 1))
      ..markReadBarrier = Completer<bool>();
    await _pumpScreen(tester, hub);
    final row = find.byKey(const Key('notificationItem-invitation-1'));
    await tester.tap(row);
    await tester.tap(row);
    expect(hub.markedReadIds, ['invitation-1']);
    hub.markReadBarrier!.complete(false);
    await tester.pump();
    hub.markReadBarrier = null;
    hub.markReadSucceeds = false;
    await tester.tap(row);
    await tester.pump();
    expect(hub.markedReadIds, ['invitation-1', 'invitation-1']);
  });

  testWidgets(
      'switching accounts during mark-read does not open old invitation',
      (tester) async {
    final hub = _SeededHubController(_seed(
      items: [_item(id: 'invitation-1', type: 'circle_invitation')],
      unreadCount: 1,
    ))
      ..markReadBarrier = Completer<bool>();
    final auth = StubAuthNotifier(
        initialState: const AuthState(
            status: AuthStatus.authenticated, sessionId: 'account-a'));
    final router = GoRouter(initialLocation: '/notifications', routes: [
      GoRoute(
          path: '/notifications',
          builder: (_, __) => const NotificationHistoryScreen()),
      GoRoute(
          path: '/my-invitations',
          builder: (_, __) => const Scaffold(key: Key('myInvitationsRoute'))),
    ]);
    await tester.pumpWidget(ProviderScope(overrides: [
      notificationHistoryControllerProvider.overrideWith((_) => hub),
      authControllerProvider.overrideWith((_) => auth),
    ], child: MaterialApp.router(routerConfig: router)));
    await tester.pump();
    await tester.tap(find.byKey(const Key('notificationItem-invitation-1')));
    await tester.pump();
    auth.becomeAuthenticated('account-b');
    await tester.pump();
    hub.markReadBarrier!.complete(true);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('myInvitationsRoute')), findsNothing);
  });
  testWidgets('failed mark-read keeps the invitation screen and shows error',
      (tester) async {
    final hub = _SeededHubController(_seed(
      items: [_item(id: 'invitation-1', type: 'circle_invitation')],
      unreadCount: 1,
    ))
      ..markReadSucceeds = false;
    await _pumpScreen(tester, hub);

    await tester.tap(find.byKey(const Key('notificationItem-invitation-1')));
    await tester.pump();

    expect(
        find.byKey(const Key('notificationItem-invitation-1')), findsOneWidget);
    expect(find.text('تعذّر فتح الإشعار. حاول مجدداً.'), findsOneWidget);
  });
  testWidgets(
      'circle invitation marks selected notice read and opens My Invitations',
      (tester) async {
    final hub = _SeededHubController(_seed(
      items: [_item(id: 'invitation-1', type: 'circle_invitation')],
      unreadCount: 1,
    ));
    final router = GoRouter(
      initialLocation: '/notifications',
      routes: [
        GoRoute(
          path: '/notifications',
          builder: (context, state) => const NotificationHistoryScreen(),
        ),
        GoRoute(
          path: '/my-invitations',
          builder: (context, state) => const Scaffold(
            key: Key('myInvitationsRoute'),
          ),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((_) => StubAuthNotifier(
              initialState: const AuthState(
                  status: AuthStatus.authenticated, sessionId: 'account-a'))),
          notificationHistoryControllerProvider.overrideWith((ref) => hub),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          builder: (context, child) =>
              Directionality(textDirection: TextDirection.rtl, child: child!),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    await tester.tap(
      find.byKey(const Key('notificationItem-invitation-1')),
    );
    await tester.pumpAndSettle();

    expect(hub.markedReadIds, ['invitation-1']);
    expect(find.byKey(const Key('myInvitationsRoute')), findsOneWidget);
  });

  for (final (sourceType, staysInRoom, opensRecitation) in [
    ('recitation_log', false, true),
    ('recitation_log', true, false),
    ('session', false, false),
  ]) {
    testWidgets(
        'a grade notice about a $sourceType (stays in a live room: '
        '$staysInRoom) '
        'opens a recitation: $opensRecitation', (tester) async {
      final hub = _SeededHubController(_seed(
        items: [
          _item(
            id: 'grade-1',
            type: 'grade_posted',
            source: NotificationSourceRef(type: sourceType, id: 'recitation-9'),
          ),
        ],
        unreadCount: 1,
      ));
      final router = GoRouter(initialLocation: '/notifications', routes: [
        GoRoute(
            path: '/notifications',
            builder: (_, __) => const NotificationHistoryScreen()),
        GoRoute(
            path: '/progress/recitations/:id',
            builder: (_, state) =>
                Scaffold(body: Text('opened ${state.pathParameters['id']}'))),
      ]);
      await tester.pumpWidget(ProviderScope(overrides: [
        notificationHistoryControllerProvider.overrideWith((_) => hub),
        leaveLiveRoomProvider
            .overrideWithValue(({aboutSessionId}) async => !staysInRoom),
        authControllerProvider.overrideWith((_) => StubAuthNotifier(
            initialState: const AuthState(
                status: AuthStatus.authenticated, sessionId: 'account-a'))),
      ], child: MaterialApp.router(routerConfig: router)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('notificationItem-grade-1')));
      await tester.pumpAndSettle();

      expect(hub.markedReadIds, ['grade-1']);
      expect(find.text('opened recitation-9'),
          opensRecitation ? findsOneWidget : findsNothing);
      if (opensRecitation) router.pop();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('notificationItem-grade-1')), findsOneWidget,
          reason: 'Back returns to the list');
    });
  }

  for (final (type, source, path) in [
    ('excuse_requested', 'excuse_request', '/excuses/request-9/review'),
    ('excuse_decided', 'excuse_request', '/excuses/request-9'),
    (
      'ownership_transfer_requested',
      'ownership_transfer',
      '/ownership-requests/request-9'
    ),
    ('ownership_transfer_decided', 'ownership_transfer', '/account-closure'),
    ('circle_join_requested', 'circle', '/circles/request-9/join-requests'),
    ('circle_join_resolved', 'circle', '/circles'),
    ('circle_archived', 'circle', '/circles/request-9/details'),
    ('circle_takeover_available', 'circle', '/circles/request-9/details'),
    ('circle_reopened', 'circle', '/circles/request-9/details'),
    ('report_received', 'report', '/staff/reports/request-9'),
    ('account_warning', 'account_action', '/warnings'),
  ]) {
    for (final staysInRoom in [false, true]) {
      testWidgets('$type opens its screen (stays in a live room: $staysInRoom)',
          (tester) async {
        final hub = _SeededHubController(_seed(
          items: [
            _item(
              id: 'excuse-1',
              type: type,
              source: NotificationSourceRef(type: source, id: 'request-9'),
            ),
          ],
          unreadCount: 1,
        ));
        final router = GoRouter(initialLocation: '/notifications', routes: [
          GoRoute(
              path: '/notifications',
              builder: (_, __) => const NotificationHistoryScreen()),
          for (final route in [
            '/excuses/:id',
            '/excuses/:id/review',
            '/ownership-requests/:id',
            '/account-closure',
            '/circles/:id/join-requests',
            '/circles/:id/details',
            '/circles',
            '/staff/reports/:id',
            '/warnings',
          ])
            GoRoute(
                path: route,
                builder: (_, state) =>
                    Scaffold(body: Text('opened ${state.matchedLocation}'))),
        ]);
        await tester.pumpWidget(ProviderScope(overrides: [
          notificationHistoryControllerProvider.overrideWith((_) => hub),
          leaveLiveRoomProvider
              .overrideWithValue(({aboutSessionId}) async => !staysInRoom),
          authControllerProvider.overrideWith((_) => StubAuthNotifier(
              initialState: const AuthState(
                  status: AuthStatus.authenticated, sessionId: 'account-a'))),
        ], child: MaterialApp.router(routerConfig: router)));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('notificationItem-excuse-1')));
        await tester.pumpAndSettle();

        expect(hub.markedReadIds, ['excuse-1']);
        expect(find.text('opened $path'),
            staysInRoom ? findsNothing : findsOneWidget);
      });
    }
  }

  for (final direction in TextDirection.values) {
    testWidgets(
        'grade, excuse and ownership notices fit 320dp at 200% text (${direction.name})',
        (tester) async {
      await useSmallPhone(tester);
      const types = [
        'grade_posted',
        'excuse_requested',
        'excuse_decided',
        'ownership_transfer_requested',
        'ownership_transfer_decided',
      ];
      final hub = _SeededHubController(_seed(
        items: [for (final type in types) _item(id: type, type: type)],
        unreadCount: types.length,
        nextCursor: 'older',
      ));
      await _pumpScreen(tester, hub,
          theme: halaqatyLightTheme(), builder: largeText(direction));

      await expectReachable(
          tester, find.byKey(const Key('notificationSettingsButton')));
      await tapReachable(
          tester, find.byKey(const Key('notificationMarkAllRead')));
      expect(hub.markAllCalls, 1);
      for (final type in types) {
        final row = find.byKey(ValueKey('notificationItem-$type'));
        await tester.scrollUntilVisible(row, 100);
        await expectReachable(tester, row);
      }
      final loadMore = find.byKey(const Key('notificationHistoryLoadMore'));
      await tester.scrollUntilVisible(loadMore, 100);
      await tapReachable(tester, loadMore);
      expect(hub.loadMoreCalls, 1);
    });
  }

  testWidgets('read all is an explicit action', (tester) async {
    final hub = _SeededHubController(_seed(
      items: [_item(id: 'n-1', type: 'session_started')],
      unreadCount: 1,
    ));
    await _pumpScreen(tester, hub);
    expect(hub.markAllCalls, 0);
    await tester.tap(find.byKey(const Key('notificationMarkAllRead')));
    await tester.pump();
    expect(hub.markAllCalls, 1);
  });
  testWidgets('resolves Arabic-first copy for known types and keys each row',
      (tester) async {
    final hub = _SeededHubController(_seed(
      items: [
        _item(id: 'n-1', type: 'session_started'),
        _item(id: 'n-2', type: 'future_event'),
      ],
      unreadCount: 3,
    ));
    await _pumpScreen(tester, hub);

    expect(find.byKey(const Key('notificationItem-n-1')), findsOneWidget);
    expect(find.byKey(const Key('notificationItem-n-2')), findsOneWidget);
    // Known type: Arabic display copy, never the server fallback.
    expect(find.text('بدأت الجلسة'), findsOneWidget);
    expect(find.text('بدأت جلسة الحلقة الآن؛ يمكنك الانضمام.'), findsOneWidget);
    expect(find.text('server title n-1'), findsNothing);
    // Unknown/future type: falls back to the server copy verbatim.
    expect(find.text('server title n-2'), findsOneWidget);
    expect(find.text('server body n-2'), findsOneWidget);
    // Entry reconciliation fired exactly once (post-frame).
    expect(hub.loadCalls, 1);
  });

  testWidgets('renders unread dots only for unread rows and the date and time',
      (tester) async {
    final hub = _SeededHubController(_seed(
      items: [
        _item(id: 'n-1', type: 'session_started'),
        _item(id: 'n-2', type: 'session_started', isRead: true),
      ],
      unreadCount: 1,
    ));
    await _pumpScreen(tester, hub);

    expect(find.byIcon(Icons.fiber_manual_record), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('notificationItem-n-2')),
        matching: find.byIcon(Icons.fiber_manual_record),
      ),
      findsNothing,
    );
    final time =
        localizedTime(DateTime.utc(2026, 10, 25, 18, 30).toLocal(), true);
    expect(find.text('25/10/2026 · $time'), findsNWidgets(2));
  });

  testWidgets(
      'unread marker contrasts with scaffold in both themes and directions',
      (tester) async {
    for (final theme in [halaqatyLightTheme(), halaqatyDarkTheme()]) {
      for (final direction in TextDirection.values) {
        final hub = _SeededHubController(_seed(
          items: [_item(id: 'n-1', type: 'session_started')],
          unreadCount: 1,
        ));
        await _pumpScreen(tester, hub, theme: theme, direction: direction);
        final marker =
            tester.widget<Icon>(find.byIcon(Icons.fiber_manual_record));
        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
        final foreground = marker.color!.computeLuminance();
        final background =
            (scaffold.backgroundColor ?? theme.scaffoldBackgroundColor)
                .computeLuminance();
        final contrast = foreground > background
            ? (foreground + 0.05) / (background + 0.05)
            : (background + 0.05) / (foreground + 0.05);
        expect(contrast, greaterThanOrEqualTo(3));
        expect(marker.semanticLabel,
            direction == TextDirection.rtl ? 'غير مقروء' : 'Unread');
        await tester.pumpWidget(const SizedBox.shrink());
      }
    }
  });

  testWidgets('empty state shows the branded empty card without retry',
      (tester) async {
    final hub = _SeededHubController(_seed(unreadCount: 0));
    await _pumpScreen(tester, hub);

    expect(find.byKey(const Key('notificationHistoryEmpty')), findsOneWidget);
    expect(find.text('لا توجد إشعارات بعد'), findsOneWidget);
    expect(find.text('إعادة المحاولة'), findsNothing);
  });

  testWidgets('unavailable history does not claim notifications are empty',
      (tester) async {
    for (final direction in [TextDirection.rtl, TextDirection.ltr]) {
      final hub = _SeededHubController(_seed(
        status: NotificationHistoryStatus.unavailable,
      ));
      await _pumpScreen(tester, hub, direction: direction);
      expect(
        find.text(direction == TextDirection.rtl
            ? 'الإشعارات غير متاحة حالياً'
            : 'Notifications are unavailable'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('notificationHistoryEmpty')), findsNothing);
      expect(
        find.ancestor(
          of: find.byKey(const Key('notificationHistoryUnavailable')),
          matching: find.byWidgetPredicate((widget) =>
              widget is Semantics && widget.properties.liveRegion == true),
        ),
        findsOneWidget,
      );
      hub.recoverOnLoad = true;
      await tester
          .tap(find.byKey(const Key('notificationHistoryUnavailableRetry')));
      await tester.pump();
      expect(find.byKey(const Key('notificationHistoryEmpty')), findsOneWidget);
      expect(find.byKey(const Key('notificationHistoryUnavailable')),
          findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('error state maps to safe copy with the retry affordance',
      (tester) async {
    final hub = _SeededHubController(_seed(
      status: NotificationHistoryStatus.error,
    ));
    await _pumpScreen(tester, hub);

    expect(find.byKey(const Key('notificationHistoryRetry')), findsOneWidget);
    expect(find.text('لا توجد إشعارات بعد'), findsNothing);
    expect(find.text('تعذّر تحميل الإشعارات'), findsOneWidget);
    expect(find.text('إعادة المحاولة'), findsOneWidget);
    expect(hub.loadCalls, 1);

    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pump();
    expect(hub.loadCalls, 2);
  });

  testWidgets(
      'existing notifications remain visible after an error and refresh',
      (tester) async {
    final hub = _SeededHubController(_seed(
      items: [_item(id: 'n-1', type: 'session_started')],
      unreadCount: 1,
      failure: NotificationHistoryFailure.network,
    ));
    await _pumpScreen(tester, hub);

    expect(find.byKey(const Key('notificationItem-n-1')), findsOneWidget);
    expect(find.text('حدث خطأ في الإشعارات. حدّث القائمة للتحقق من حالتها.'),
        findsOneWidget);
    hub.recoverOnLoad = true;
    await tester.tap(find.text('تحديث القائمة'));
    await tester.pump();

    expect(hub.loadCalls, 2);
    expect(find.byKey(const Key('notificationItem-n-1')), findsOneWidget);
    expect(find.text('حدث خطأ في الإشعارات. حدّث القائمة للتحقق من حالتها.'),
        findsNothing);
  });

  testWidgets('load more appears only with a cursor and records the call',
      (tester) async {
    final hub = _SeededHubController(_seed(
      items: [_item(id: 'n-1', type: 'session_started')],
      nextCursor: 'opaque',
      unreadCount: 1,
    ));
    await _pumpScreen(tester, hub);

    final button = find.byKey(const Key('notificationHistoryLoadMore'));
    expect(button, findsOneWidget);
    expect(hub.loadMoreCalls, 0);
    await tester.tap(button);
    await tester.pump();
    expect(hub.loadMoreCalls, 1);
  });

  testWidgets('load more is absent when the history is exhausted',
      (tester) async {
    final hub = _SeededHubController(_seed(
      items: [_item(id: 'n-1', type: 'session_started')],
      unreadCount: 1,
    ));
    await _pumpScreen(tester, hub);

    expect(find.byKey(const Key('notificationHistoryLoadMore')), findsNothing);
  });

  test('badge label caps at 99+', () {
    expect(NotificationBell.badgeLabel(7), '7');
    expect(NotificationBell.badgeLabel(99), '99');
    expect(NotificationBell.badgeLabel(120), '99+');
  });

  testWidgets('bell shows the exact server count and opens the center',
      (tester) async {
    await _pumpBellWithRouter(
      tester,
      _seed(unreadCount: 2),
    );
    expect(find.text('2'), findsOneWidget);
    await tester.tap(find.byKey(const Key('homeNotificationsAction')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('NC-SCREEN')), findsOneWidget);
  });

  for (final (count, label) in [
    (1, '1 unread notification'),
    (2, '2 unread notifications'),
  ]) {
    testWidgets('bell reads out "$label" in English', (tester) async {
      await _pumpBellWithRouter(tester, _seed(unreadCount: count));
      expect(tester.widget<Text>(find.text('$count')).semanticsLabel, label);
    });
  }

  testWidgets('bell hides the badge when the count is unknown (no session)',
      (tester) async {
    await _pumpBellWithRouter(tester, _seed());
    expect(find.text('0'), findsNothing);
    expect(find.text('2'), findsNothing);
    expect(find.byKey(const Key('homeNotificationsAction')), findsOneWidget);
  });
}
