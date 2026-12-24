import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/notifications/application/notification_preferences_controller.dart';
import 'package:halaqaty_mobile/features/notifications/application/notification_history_controller.dart';
import 'package:halaqaty_mobile/features/notifications/data/notification_repository.dart';
import 'package:halaqaty_mobile/features/notifications/domain/notification_models.dart';
import 'package:halaqaty_mobile/features/notifications/presentation/notification_preferences_screen.dart';
import '../../../helpers/small_phone.dart';
import '../../../helpers/stub_auth_notifier.dart';

void main() {
  for (final rtl in [false, true]) {
    testWidgets('explains a load failure and retries (${rtl ? 'RTL' : 'LTR'})',
        (tester) async {
      final repository = _PreferencesRepository(_preferences(enabled: true))
        ..failNextLoad = true;
      await tester.pumpWidget(ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((_) => StubAuthNotifier()),
          notificationRepositoryProvider.overrideWithValue(repository),
          notificationCredentialsProvider.overrideWithValue(_Credentials()),
        ],
        child: MaterialApp(
          theme: rtl ? ThemeData.dark() : ThemeData.light(),
          home: Directionality(
            textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
            child: const NotificationPreferencesScreen(),
          ),
        ),
      ));
      expect(find.byType(HalaqatyLoading), findsOneWidget);
      expect(
        find.text(rtl
            ? 'تعذّر تحميل إعدادات الإشعارات.'
            : 'Could not load notification settings.'),
        findsNothing,
      );
      await tester.pumpAndSettle();

      expect(
        find.text(rtl
            ? 'تعذّر تحميل إعدادات الإشعارات.'
            : 'Could not load notification settings.'),
        findsOneWidget,
      );
      await tester.tap(find.text(rtl ? 'إعادة المحاولة' : 'Retry'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('quietHoursEnabled')), findsOneWidget);
    });
  }

  testWidgets('settings reload when the authenticated account changes',
      (tester) async {
    final auth = StubAuthNotifier(
      initialState: const AuthState(
        status: AuthStatus.authenticated,
        sessionId: 'session-1',
      ),
    );
    final repository = _PreferencesRepository(_preferences(enabled: false))
      ..bySession = {
        'session-1': _preferences(enabled: false),
        'session-2': _preferences(enabled: true),
      };
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authControllerProvider.overrideWith((_) => auth),
        notificationRepositoryProvider.overrideWithValue(repository),
        notificationCredentialsProvider
            .overrideWithValue(_SessionCredentials(auth)),
      ],
      child: const MaterialApp(home: NotificationPreferencesScreen()),
    ));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<SwitchListTile>(
              find.byKey(const Key('notificationPreference-group_message')))
          .value,
      isFalse,
    );

    auth.becomeAuthenticated('session-2');
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<SwitchListTile>(
              find.byKey(const Key('notificationPreference-group_message')))
          .value,
      isTrue,
    );
    expect(repository.requestedSessions, ['session-1', 'session-2']);
  });

  test('provider reloads preferences after the authenticated account changes',
      () async {
    final firstUserPreferences = _preferences(enabled: false);
    final secondUserPreferences = _preferences(enabled: true);
    final repository = _PreferencesRepository(firstUserPreferences)
      ..bySession = {
        'session-1': firstUserPreferences,
        'session-2': secondUserPreferences,
      };
    final auth = StubAuthNotifier(
      initialState: const AuthState(
        status: AuthStatus.authenticated,
        sessionId: 'session-1',
      ),
    );
    final container = ProviderContainer(overrides: [
      authControllerProvider.overrideWith((_) => auth),
      notificationRepositoryProvider.overrideWithValue(repository),
      notificationCredentialsProvider
          .overrideWithValue(_SessionCredentials(auth)),
    ]);
    addTearDown(container.dispose);
    container.listen(
        notificationPreferencesControllerProvider, (previous, next) {});
    await container
        .read(notificationPreferencesControllerProvider.notifier)
        .load();

    expect(
      container
          .read(notificationPreferencesControllerProvider)
          .preferences
          ?.types
          .singleWhere((preference) => preference.type == 'group_message')
          .enabled,
      isFalse,
    );

    auth.becomeAuthenticated('session-2');
    expect(
      container.read(notificationPreferencesControllerProvider).preferences,
      isNull,
      reason: 'a new session must not retain the previous account settings',
    );
    await container
        .read(notificationPreferencesControllerProvider.notifier)
        .load();

    expect(
      container
          .read(notificationPreferencesControllerProvider)
          .preferences
          ?.types
          .singleWhere((preference) => preference.type == 'group_message')
          .enabled,
      isTrue,
    );
    expect(repository.requestedSessions, ['session-1', 'session-2']);
  });

  test('late preference response after account switch is ignored', () async {
    final firstUserPreferences = _preferences(enabled: false);
    final secondUserPreferences = _preferences(enabled: true);
    final repository = _PreferencesRepository(firstUserPreferences)
      ..bySession = {
        'session-1': firstUserPreferences,
        'session-2': secondUserPreferences,
      }
      ..barriers = {'session-1': Completer<NotificationPreferences>()};
    final auth = StubAuthNotifier(
      initialState: const AuthState(
        status: AuthStatus.authenticated,
        sessionId: 'session-1',
      ),
    );
    final container = ProviderContainer(overrides: [
      authControllerProvider.overrideWith((_) => auth),
      notificationRepositoryProvider.overrideWithValue(repository),
      notificationCredentialsProvider
          .overrideWithValue(_SessionCredentials(auth)),
    ]);
    addTearDown(container.dispose);
    container.listen(
        notificationPreferencesControllerProvider, (previous, next) {});
    final firstLoad = container
        .read(notificationPreferencesControllerProvider.notifier)
        .load();
    await repository.requestStarted.future;

    auth.becomeAuthenticated('session-2');
    await container
        .read(notificationPreferencesControllerProvider.notifier)
        .load();
    repository.barriers!['session-1']!.complete(firstUserPreferences);
    await expectLater(firstLoad, completes);

    expect(
      container
          .read(notificationPreferencesControllerProvider)
          .preferences
          ?.types
          .singleWhere((preference) => preference.type == 'group_message')
          .enabled,
      isTrue,
    );
  });

  test('loads settings and saves a per-type preference through the API',
      () async {
    final repository = _PreferencesRepository(_preferences(enabled: true));
    final controller = NotificationPreferencesController(
      repository: repository,
      credentials: _Credentials(),
    );

    await controller.load();
    await controller.setTypeEnabled('group_message', false);

    expect(
      controller.state.preferences?.types
          .singleWhere((preference) => preference.type == 'group_message')
          .enabled,
      isFalse,
    );
    expect(repository.lastRequest?.types, [
      (type: 'group_message', enabled: false),
    ]);
  });

  test('saves quiet hours without changing the profile timezone', () async {
    final repository = _PreferencesRepository(_preferences(enabled: true));
    final controller = NotificationPreferencesController(
      repository: repository,
      credentials: _Credentials(),
    );
    await controller.load();

    await controller.setQuietHours(const NotificationQuietHours(
      enabled: false,
      startLocal: '23:00',
      endLocal: '06:00',
      timezone: 'Africa/Cairo',
    ));

    expect(repository.lastRequest?.quietHours?.startLocal, '23:00');
    expect(controller.state.preferences?.quietHours.timezone, 'Africa/Cairo');
  });

  testWidgets('shows locked types and quiet hours in Arabic', (tester) async {
    final repository = _PreferencesRepository(_preferences(enabled: true));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authControllerProvider.overrideWith((_) => StubAuthNotifier()),
        notificationRepositoryProvider.overrideWithValue(repository),
        notificationCredentialsProvider.overrideWithValue(_Credentials()),
      ],
      child: const MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: NotificationPreferencesScreen(),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('إعدادات الإشعارات'), findsOneWidget);
    expect(find.text('ساعات الهدوء'), findsOneWidget);
    expect(find.textContaining('القاهرة'), findsOneWidget);
    expect(find.byKey(const Key('notificationPreference-group_message')),
        findsOneWidget);
    final locked =
        find.byKey(const Key('notificationPreference-session_reminder'));
    expect(find.descendant(of: locked, matching: find.text('دائمًا')),
        findsOneWidget);
    expect(find.descendant(of: locked, matching: find.byType(Switch)),
        findsNothing);
    await tester
        .tap(find.byKey(const Key('notificationPreference-group_message')));
    await tester.pump();
    expect(repository.lastRequest?.types?.single.enabled, isFalse);
  });

  testWidgets('groups the settings by topic', (tester) async {
    tester.view.physicalSize = const Size(400, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_screen(_PreferencesRepository(_types([
      'future_event',
      'group_message',
      'circle_archived',
      'grade_posted',
      'session_started',
    ]))));
    await tester.pumpAndSettle();

    final rows = [
      'Quiet hours',
      'Sessions and excuses',
      'Session started',
      'My recitation',
      'My recitation grade',
      'Circles',
      'Circle archived',
      'Messages',
      'Circle messages',
      'Other',
      'future_event',
    ];
    final tops = [
      for (final row in rows) tester.getTopLeft(find.text(row).first).dy
    ];
    expect(tops, [...tops]..sort());
  });

  for (final direction in TextDirection.values) {
    testWidgets('no current type shows its technical name (${direction.name})',
        (tester) async {
      tester.view.physicalSize = const Size(400, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const types = [
        'session_reminder',
        'group_message',
        'private_message',
        'grade_posted',
        'circle_invitation',
        'queue_next_soon',
        'queue_your_turn',
        'student_joined_circle',
        'circle_archived',
        'session_started',
        'session_ended',
        'excuse_requested',
        'excuse_decided',
        'ownership_transfer_requested',
        'ownership_transfer_decided',
        'circle_join_requested',
        'circle_join_resolved',
        'circle_takeover_available',
        'circle_reopened',
        'account_warning',
      ];
      await tester.pumpWidget(_screen(_PreferencesRepository(_types(types)),
          builder: (_, child) =>
              Directionality(textDirection: direction, child: child!)));
      await tester.pumpAndSettle();

      for (final type in types) {
        expect(find.byKey(Key('notificationPreference-$type')), findsOneWidget);
        expect(find.text(type), findsNothing);
      }
    });
  }

  testWidgets('a type for app staff is left out, since everyone sees this',
      (tester) async {
    await tester.pumpWidget(_screen(_PreferencesRepository(
        _types(['session_started', 'report_received']))));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('notificationPreference-session_started')),
        findsOneWidget);
    expect(find.byKey(const Key('notificationPreference-report_received')),
        findsNothing);
  });

  testWidgets('a failed save is announced above the list', (tester) async {
    final repository = _PreferencesRepository(_preferences(enabled: true))
      ..failsSaves = true;
    await tester.pumpWidget(_screen(repository));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('quietHoursEnabled')));
    await tester.pumpAndSettle();

    final error = find.text('Could not save settings. Please retry.');
    expect(error, findsOneWidget);
    expect(find.ancestor(of: error, matching: find.byType(ListView)),
        findsNothing);
    expect(
        find.ancestor(
            of: error,
            matching: find.byWidgetPredicate((widget) =>
                widget is Semantics && widget.properties.liveRegion == true)),
        findsOneWidget);
  });

  testWidgets('fits 320dp at 200% text', (tester) async {
    await useSmallPhone(tester);
    await tester.pumpWidget(_screen(
        _PreferencesRepository(_types(['student_joined_circle'])),
        builder: largeText(TextDirection.rtl)));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('انضمام طالب إلى حلقتي'), 200);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows quiet-hours controls in English LTR', (tester) async {
    final repository = _PreferencesRepository(_preferences(enabled: true));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authControllerProvider.overrideWith((_) => StubAuthNotifier()),
        notificationRepositoryProvider.overrideWithValue(repository),
        notificationCredentialsProvider.overrideWithValue(_Credentials()),
      ],
      child: const MaterialApp(home: NotificationPreferencesScreen()),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Notification settings'), findsOneWidget);
    expect(find.text('Quiet hours'), findsOneWidget);
    expect(find.text('Start'), findsOneWidget);
    expect(find.text('Time zone'), findsOneWidget);
  });
}

Widget _screen(_PreferencesRepository repository,
        {TransitionBuilder? builder}) =>
    ProviderScope(
      overrides: [
        authControllerProvider.overrideWith((_) => StubAuthNotifier()),
        notificationRepositoryProvider.overrideWithValue(repository),
        notificationCredentialsProvider.overrideWithValue(_Credentials()),
      ],
      child: MaterialApp(
          builder: builder, home: const NotificationPreferencesScreen()),
    );

NotificationPreferences _types(List<String> types) => NotificationPreferences(
      types: [
        for (final type in types)
          NotificationTypePreference(
            type: type,
            enabled: true,
            configurable: true,
            defaultEnabled: true,
          ),
      ],
      quietHours: _preferences(enabled: true).quietHours,
    );

NotificationPreferences _preferences({
  required bool enabled,
  NotificationQuietHours? quietHours,
}) =>
    NotificationPreferences(
      types: [
        const NotificationTypePreference(
          type: 'session_reminder',
          enabled: true,
          configurable: false,
          defaultEnabled: true,
        ),
        NotificationTypePreference(
          type: 'group_message',
          enabled: enabled,
          configurable: true,
          defaultEnabled: true,
        ),
      ],
      quietHours: quietHours ??
          const NotificationQuietHours(
            enabled: true,
            startLocal: '22:00',
            endLocal: '07:00',
            timezone: 'Africa/Cairo',
          ),
    );

class _PreferencesRepository implements NotificationRepository {
  _PreferencesRepository(this.preferences);

  NotificationPreferences preferences;
  bool failNextLoad = false;
  bool failsSaves = false;
  Map<String, NotificationPreferences>? bySession;
  Map<String, Completer<NotificationPreferences>>? barriers;
  UpdateNotificationPreferencesRequest? lastRequest;
  final requestedSessions = <String>[];
  final requestStarted = Completer<void>();

  @override
  Future<NotificationPreferences> getPreferences({
    required String firebaseIdToken,
    required String sessionId,
  }) async {
    requestedSessions.add(sessionId);
    if (failNextLoad) {
      failNextLoad = false;
      throw Exception('load failed');
    }
    if (!requestStarted.isCompleted) requestStarted.complete();
    final barrier = barriers?[sessionId];
    if (barrier != null) return barrier.future;
    return bySession?[sessionId] ?? preferences;
  }

  @override
  Future<NotificationPreferences> updatePreferences({
    required String firebaseIdToken,
    required String sessionId,
    required UpdateNotificationPreferencesRequest request,
  }) async {
    lastRequest = request;
    if (failsSaves) throw Exception('save failed');
    preferences = _preferences(
      enabled: request.types?.single.enabled ??
          preferences.types
              .singleWhere((item) => item.type == 'group_message')
              .enabled,
      quietHours: request.quietHours ?? preferences.quietHours,
    );
    return preferences;
  }

  @override
  Future<NotificationPage> list({
    required String firebaseIdToken,
    required String sessionId,
    String? cursor,
    int? limit,
  }) =>
      throw UnimplementedError();

  @override
  Future<int> markRead({
    required String firebaseIdToken,
    required String sessionId,
    required String notificationId,
  }) =>
      throw UnimplementedError();

  @override
  Future<int> markAllRead({
    required String firebaseIdToken,
    required String sessionId,
  }) =>
      throw UnimplementedError();
}

class _Credentials implements NotificationCredentialsSource {
  @override
  Future<NotificationCredentials> load() async => const NotificationCredentials(
        firebaseIdToken: 'firebase-token',
        sessionId: 'session-id',
      );
}

class _SessionCredentials implements NotificationCredentialsSource {
  _SessionCredentials(this.auth);

  final StubAuthNotifier auth;

  @override
  Future<NotificationCredentials> load() async => NotificationCredentials(
        firebaseIdToken: 'firebase-token',
        sessionId: auth.state.sessionId!,
      );
}
