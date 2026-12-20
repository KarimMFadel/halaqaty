import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/notifications/application/notification_history_controller.dart';
import 'package:halaqaty_mobile/features/notifications/data/notification_realtime_client.dart';
import 'package:halaqaty_mobile/features/notifications/data/notification_repository.dart';
import 'package:halaqaty_mobile/features/notifications/domain/notification_models.dart';
import 'package:halaqaty_mobile/features/notifications/presentation/notification_bell.dart';
import 'package:halaqaty_mobile/features/notifications/presentation/notification_history_screen.dart';
import 'package:integration_test/integration_test.dart';

import '../test/helpers/stub_auth_notifier.dart';
import '../test/helpers/halaqaty_test_app.dart';

class _HistoryRepository implements NotificationRepository {
  _HistoryRepository(this.items);

  final List<NotificationItem> items;

  int get unreadCount => items.where((item) => !item.isRead).length;

  @override
  Future<NotificationPage> list({
    required String firebaseIdToken,
    required String sessionId,
    String? cursor,
    int? limit,
  }) async =>
      NotificationPage(
        items: List.unmodifiable(items),
        nextCursor: null,
        unreadCount: unreadCount,
      );

  @override
  Future<int> markRead({
    required String firebaseIdToken,
    required String sessionId,
    required String notificationId,
  }) async {
    final index = items.indexWhere((item) => item.id == notificationId);
    if (index >= 0 && !items[index].isRead) {
      items[index] = _read(items[index]);
    }
    return unreadCount;
  }

  @override
  Future<int> markAllRead({
    required String firebaseIdToken,
    required String sessionId,
  }) async {
    for (var index = 0; index < items.length; index++) {
      items[index] = _read(items[index]);
    }
    return unreadCount;
  }

  NotificationItem _read(NotificationItem item) => NotificationItem(
        id: item.id,
        type: item.type,
        title: item.title,
        body: item.body,
        source: item.source,
        createdAt: item.createdAt,
        isRead: true,
      );

  @override
  Future<NotificationPreferences> getPreferences({
    required String firebaseIdToken,
    required String sessionId,
  }) =>
      throw UnimplementedError();

  @override
  Future<NotificationPreferences> updatePreferences({
    required String firebaseIdToken,
    required String sessionId,
    required UpdateNotificationPreferencesRequest request,
  }) =>
      throw UnimplementedError();
}

class _Credentials implements NotificationCredentialsSource {
  @override
  Future<NotificationCredentials> load() async => const NotificationCredentials(
        firebaseIdToken: 'integration-token',
        sessionId: 'integration-session',
      );
}

class _RealtimeClient implements NotificationRealtimeClient {
  final eventsController =
      StreamController<NotificationRealtimeEvent>.broadcast();
  bool _connected = true;

  void emit(NotificationRealtimeEvent event) {
    if (_connected) eventsController.add(event);
  }

  void disconnect() => _connected = false;

  void reconnect() {
    _connected = true;
    eventsController.add(const NotificationRealtimeEvent.reconnected());
  }

  @override
  Stream<NotificationRealtimeEvent> events(
    NotificationCredentials credentials, {
    Future<NotificationCredentials> Function()? loadCredentials,
  }) =>
      eventsController.stream;

  @override
  Future<void> dispose() => eventsController.close();
}

NotificationItem _item(String id, String type) => NotificationItem(
      id: id,
      type: type,
      title: 'Notification $id',
      body: 'A new notification',
      source: const NotificationSourceRef(type: 'circle', id: 'circle-1'),
      createdAt: DateTime.utc(2026, 11, 24),
      isRead: false,
    );

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('reconnect reconciles lifecycle notices without duplicates',
      (tester) async {
    final repository = _HistoryRepository([]);
    final realtime = _RealtimeClient();
    addTearDown(realtime.dispose);
    final auth = StubAuthNotifier(
      initialState: const AuthState(
        status: AuthStatus.authenticated,
        sessionId: 'integration-session',
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((ref) => auth),
          notificationRepositoryProvider.overrideWithValue(repository),
          notificationCredentialsProvider.overrideWithValue(_Credentials()),
          notificationRealtimeClientProvider.overrideWithValue(realtime),
        ],
        child: const HalaqatyTestApp(
          home: Scaffold(
            appBar: PreferredSize(
              preferredSize: Size.fromHeight(56),
              child: NotificationBell(),
            ),
            body: NotificationHistoryScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    repository.items.add(_item('session-start', 'session_started'));
    realtime.emit(const NotificationRealtimeEvent(
      unreadCount: 1,
      notificationId: 'session-start',
    ));
    await tester.pumpAndSettle();
    expect(find.text('1'), findsOneWidget);

    realtime.disconnect();
    repository.items.insert(0, _item('session-end', 'session_ended'));
    realtime.emit(const NotificationRealtimeEvent(
      unreadCount: 2,
      notificationId: 'session-end',
    ));
    await tester.pumpAndSettle();
    expect(find.text('1'), findsOneWidget);
    realtime.reconnect();
    await tester.pumpAndSettle();
    expect(find.text('2'), findsOneWidget);
    expect(find.byKey(const Key('notificationItem-session-start')),
        findsOneWidget);
    expect(
        find.byKey(const Key('notificationItem-session-end')), findsOneWidget);

    realtime.disconnect();
    realtime.reconnect();
    await tester.pumpAndSettle();
    expect(find.text('2'), findsOneWidget);
    expect(find.byKey(const Key('notificationItem-session-start')),
        findsOneWidget);
    expect(
        find.byKey(const Key('notificationItem-session-end')), findsOneWidget);
  });

  testWidgets('notification actions update the authoritative badge and route',
      (tester) async {
    final repository = _HistoryRepository([
      _item('notice-1', 'session_reminder'),
      _item('notice-2', 'circle_invitation'),
    ]);
    final router = GoRouter(
      initialLocation: '/notifications',
      routes: [
        GoRoute(
          path: '/notifications',
          builder: (context, state) => const NotificationHistoryScreen(),
        ),
        GoRoute(
          path: '/home',
          builder: (context, state) => Scaffold(
            appBar: AppBar(actions: [const NotificationBell()]),
          ),
        ),
        GoRoute(
          path: '/my-invitations',
          builder: (context, state) => const Scaffold(
            body: Center(child: Text('My invitations')),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    final realtime = _RealtimeClient();
    addTearDown(realtime.dispose);
    final auth = StubAuthNotifier(
      initialState: const AuthState(
        status: AuthStatus.authenticated,
        sessionId: 'integration-session',
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((ref) => auth),
          notificationRepositoryProvider.overrideWithValue(repository),
          notificationCredentialsProvider.overrideWithValue(_Credentials()),
          notificationRealtimeClientProvider.overrideWithValue(realtime),
        ],
        child: HalaqatyTestApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('notificationItem-notice-1')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('notificationItem-notice-1')),
        matching: find.byIcon(Icons.fiber_manual_record),
      ),
      findsNothing,
    );

    router.go('/home');
    await tester.pumpAndSettle();
    expect(find.text('1'), findsOneWidget);

    router.go('/notifications');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('notificationMarkAllRead')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('notificationItem-notice-2')),
        matching: find.byIcon(Icons.fiber_manual_record),
      ),
      findsNothing,
    );

    router.go('/home');
    await tester.pumpAndSettle();
    expect(tester.widget<Badge>(find.byType(Badge)).isLabelVisible, isFalse);

    router.go('/notifications');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('notificationItem-notice-2')));
    await tester.pumpAndSettle();
    expect(find.text('My invitations'), findsOneWidget);
  });
}
