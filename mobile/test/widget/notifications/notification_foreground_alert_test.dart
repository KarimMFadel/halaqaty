import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/app/app_locale_controller.dart';
import 'package:halaqaty_mobile/features/notifications/application/notification_fcm_controller.dart';
import 'package:halaqaty_mobile/features/notifications/application/notification_history_controller.dart';
import 'package:halaqaty_mobile/features/notifications/application/notification_preferences_controller.dart';
import 'package:halaqaty_mobile/features/notifications/data/notification_repository.dart';
import 'package:halaqaty_mobile/features/notifications/domain/notification_models.dart';
import 'package:halaqaty_mobile/features/notifications/presentation/notification_foreground_alert.dart';

void main() {
  testWidgets('enabled type shows safe Arabic copy and refreshes unread state',
      (tester) async {
    final harness = _Harness(preferenceEnabled: true);
    addTearDown(harness.close);
    await tester.pumpWidget(harness.widget);

    harness.messages.add(const RemoteMessage(data: {
      'notification_id': 'aaaaaaaa-2222-2222-2222-222222222222',
      'source_ref_type': 'circle',
      'source_ref_id': 'private-source-id',
    }));
    await tester.pumpAndSettle();

    expect(find.text('رسالة جديدة في مجموعة'), findsOneWidget);
    expect(find.text('private-source-id'), findsNothing);
    expect(find.text('private message text'), findsNothing);
    expect(harness.repository.listCalls, 2);
    expect(harness.history.state.unreadCount, 3);
  });

  testWidgets('disabled type suppresses alert but retains history and unread',
      (tester) async {
    final harness = _Harness(preferenceEnabled: false);
    addTearDown(harness.close);
    await tester.pumpWidget(harness.widget);

    harness.messages.add(
      const RemoteMessage(data: {
        'notification_id': 'aaaaaaaa-2222-2222-2222-222222222222',
        'source_ref_type': 'circle',
        'source_ref_id': 'private-source-id'
      }),
    );
    await tester.pumpAndSettle();

    expect(find.byType(SnackBar), findsNothing);
    expect(harness.repository.listCalls, 2);
    expect(harness.history.state.unreadCount, 3);
  });

  testWidgets('unavailable preferences suppress alert and retain unread',
      (tester) async {
    final harness = _Harness(
      preferenceEnabled: true,
      preferencesError: true,
    );
    addTearDown(harness.close);
    await tester.pumpWidget(harness.widget);

    harness.messages.add(
      const RemoteMessage(data: {
        'notification_id': 'aaaaaaaa-2222-2222-2222-222222222222',
        'source_ref_type': 'circle',
        'source_ref_id': 'private-source-id'
      }),
    );
    await tester.pumpAndSettle();

    expect(find.byType(SnackBar), findsNothing);
    expect(harness.repository.listCalls, 2);
    expect(harness.history.state.unreadCount, 3);
  });

  testWidgets('unknown event types never show an alert', (tester) async {
    final harness = _Harness(preferenceEnabled: true);
    harness.repository.type = 'unrecognized_event';
    addTearDown(harness.close);
    await tester.pumpWidget(harness.widget);

    harness.messages.add(
      const RemoteMessage(data: {
        'notification_id': 'aaaaaaaa-2222-2222-2222-222222222222',
        'source_ref_type': 'circle',
        'source_ref_id': 'private-source-id'
      }),
    );
    await tester.pumpAndSettle();

    expect(find.byType(SnackBar), findsNothing);
    expect(harness.repository.listCalls, 2);
    expect(harness.history.state.unreadCount, 3);
  });
}

class _Harness {
  _Harness({
    required bool preferenceEnabled,
    bool preferencesError = false,
  }) {
    repository = _Repository(
      preferenceEnabled: preferenceEnabled,
      preferencesError: preferencesError,
    );
    history = NotificationHistoryController(
      repository: repository,
      credentials: _Credentials(),
      connectRealtime: (_) => const Stream<NotificationRealtimeEvent>.empty(),
      lifecycle: const Stream<AppLifecycleState>.empty(),
    );
    final fcm = NotificationFcmController(
      foregroundMessages: messages.stream,
      openTaps: const Stream<RemoteMessage>.empty(),
      initialMessage: () async => null,
      onForeground: () => unawaited(history.load()),
    );
    final preferences = NotificationPreferencesController(
      repository: repository,
      credentials: _Credentials(),
    );
    widget = ProviderScope(
      overrides: [
        platformLocaleProvider.overrideWithValue(const Locale('ar')),
        notificationFcmControllerProvider.overrideWith((ref) => fcm),
        notificationHistoryControllerProvider.overrideWith((ref) => history),
        notificationPreferencesControllerProvider
            .overrideWith((ref) => preferences),
      ],
      child: const MaterialApp(
        home: Scaffold(
          body: NotificationForegroundAlert(),
        ),
      ),
    );
  }

  final messages = StreamController<RemoteMessage>.broadcast();
  late final _Repository repository;
  late final NotificationHistoryController history;
  late final Widget widget;

  Future<void> close() => messages.close();
}

class _Repository implements NotificationRepository {
  _Repository({
    required bool preferenceEnabled,
    required this.preferencesError,
  }) : _preferences = NotificationPreferences(
          types: [
            NotificationTypePreference(
              type: 'group_message',
              enabled: preferenceEnabled,
              configurable: true,
              defaultEnabled: true,
            ),
            const NotificationTypePreference(
              type: 'unrecognized_event',
              enabled: true,
              configurable: true,
              defaultEnabled: true,
            ),
          ],
          quietHours: const NotificationQuietHours(
            enabled: true,
            startLocal: '22:00',
            endLocal: '07:00',
            timezone: 'Africa/Cairo',
          ),
        );

  final NotificationPreferences _preferences;
  final bool preferencesError;
  int listCalls = 0;
  String type = 'group_message';

  @override
  Future<NotificationPage> list({
    required String firebaseIdToken,
    required String sessionId,
    String? cursor,
    int? limit,
  }) async {
    listCalls++;
    return NotificationPage(
      items: [
        NotificationItem(
            id: 'aaaaaaaa-2222-2222-2222-222222222222',
            type: type,
            title: '',
            body: '',
            source: const NotificationSourceRef(
                type: 'circle', id: 'private-source-id'),
            createdAt: DateTime.utc(2026),
            isRead: false)
      ],
      nextCursor: null,
      unreadCount: 3,
    );
  }

  @override
  Future<int> markRead({
    required String firebaseIdToken,
    required String sessionId,
    required String notificationId,
  }) async =>
      0;

  @override
  Future<int> markAllRead({
    required String firebaseIdToken,
    required String sessionId,
  }) async =>
      0;

  @override
  Future<NotificationPreferences> getPreferences({
    required String firebaseIdToken,
    required String sessionId,
  }) async {
    if (preferencesError) throw StateError('preferences unavailable');
    return _preferences;
  }

  @override
  Future<NotificationPreferences> updatePreferences({
    required String firebaseIdToken,
    required String sessionId,
    required UpdateNotificationPreferencesRequest request,
  }) async =>
      _preferences;
}

class _Credentials implements NotificationCredentialsSource {
  @override
  Future<NotificationCredentials> load() async => const NotificationCredentials(
        firebaseIdToken: 'test-token',
        sessionId: 'test-session',
      );
}
