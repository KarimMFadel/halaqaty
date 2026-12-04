import 'package:flutter/material.dart';
import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/features/notifications/application/notification_history_controller.dart';
import 'package:halaqaty_mobile/features/notifications/data/notification_repository.dart';
import 'package:halaqaty_mobile/features/notifications/domain/notification_models.dart';
import 'package:halaqaty_mobile/features/notifications/presentation/notification_bell.dart';
import 'package:halaqaty_mobile/features/notifications/presentation/notification_history_screen.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import '../../helpers/stub_auth_notifier.dart';

NotificationItem _item({
  required String id,
  required String type,
  bool isRead = false,
}) =>
    NotificationItem(
      id: id,
      type: type,
      // Server copy: the generic fallback; the Arabic-first resolver users
      // never sees these unless the type is unknown.
      title: 'server title $id',
      body: 'server body $id',
      source: const NotificationSourceRef(type: 'session', id: 'session-1'),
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
}) =>
    NotificationHistoryState(
      items: items ?? const [],
      nextCursor: nextCursor,
      unreadCount: unreadCount,
      status: status,
    );

/// Pumps the history screen inside the RTL app direction with the seeded
/// hub provider override.
Future<void> _pumpScreen(
  WidgetTester tester,
  _SeededHubController hub,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authControllerProvider.overrideWith((_) => StubAuthNotifier(
            initialState: const AuthState(
                status: AuthStatus.authenticated, sessionId: 'account-a'))),
        notificationHistoryControllerProvider.overrideWith((ref) => hub),
      ],
      child: MaterialApp(
        builder: (context, child) =>
            Directionality(textDirection: TextDirection.rtl, child: child!),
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

  testWidgets(
      'grade notice marks read without navigating while F-007 is postponed',
      (tester) async {
    final hub = _SeededHubController(_seed(
      items: [_item(id: 'grade-1', type: 'grade_posted')],
      unreadCount: 1,
    ));
    await _pumpScreen(tester, hub);

    await tester.tap(find.byKey(const Key('notificationItem-grade-1')));
    await tester.pumpAndSettle();

    expect(hub.markedReadIds, ['grade-1']);
    expect(find.byKey(const Key('notificationItem-grade-1')), findsOneWidget);
  });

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

  testWidgets('renders unread dots only for unread rows and the date label',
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
    expect(find.text('25/10/2026'), findsNWidgets(2));
  });

  testWidgets('empty state shows the branded empty card without retry',
      (tester) async {
    final hub = _SeededHubController(_seed(unreadCount: 0));
    await _pumpScreen(tester, hub);

    expect(find.byKey(const Key('notificationHistoryEmpty')), findsOneWidget);
    expect(find.text('لا توجد إشعارات بعد'), findsOneWidget);
    expect(find.text('إعادة المحاولة'), findsNothing);
  });

  testWidgets('error state maps to safe copy with the retry affordance',
      (tester) async {
    final hub = _SeededHubController(_seed(
      status: NotificationHistoryStatus.error,
    ));
    await _pumpScreen(tester, hub);

    expect(find.byKey(const Key('notificationHistoryRetry')), findsOneWidget);
    expect(find.text('إعادة المحاولة'), findsOneWidget);
    expect(hub.loadCalls, 1);

    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pump();
    expect(hub.loadCalls, 2);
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

  testWidgets('bell hides the badge when the count is unknown (no session)',
      (tester) async {
    await _pumpBellWithRouter(tester, _seed());
    expect(find.text('0'), findsNothing);
    expect(find.text('2'), findsNothing);
    expect(find.byKey(const Key('homeNotificationsAction')), findsOneWidget);
  });
}
