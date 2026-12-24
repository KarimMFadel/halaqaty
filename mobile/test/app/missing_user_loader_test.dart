import 'dart:async';

import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/app/app_locale_controller.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';
import 'package:halaqaty_mobile/features/auth/presentation/terms_of_use_screen.dart';
import 'package:halaqaty_mobile/features/notifications/data/notification_realtime_client.dart';
import 'package:halaqaty_mobile/features/notifications/domain/notification_models.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_presence.dart';
import 'package:halaqaty_mobile/main.dart';

final _progressRow = find.byKey(const Key('openCircleProgress'));

void main() {
  testWidgets(
      'a teacher who started offline gets Circle progress when the connection '
      'returns, without a restart', (tester) async {
    final server = _Server()..isOffline = true;
    await _startApp(tester, server);

    server.isOffline = false;
    await tester.tap(find.byKey(const Key('circleLoadRetry')));
    await tester.pumpAndSettle();
    await _openCircle(tester);

    expect(_progressRow, findsOneWidget);
    expect(server.accountReads, 2);
  });

  testWidgets('an open circle gets the row when the app comes back on screen',
      (tester) async {
    final server = _Server()..accountStatus = 503;
    await _startApp(tester, server);
    await _openCircle(tester);
    expect(_progressRow, findsNothing);

    server.accountStatus = 200;
    await _returnToApp(tester);

    expect(_progressRow, findsOneWidget);
  });

  testWidgets('home keeps the next session when the account is read late',
      (tester) async {
    final server = _Server()..accountStatus = 503;
    await _startApp(tester, server);
    expect(find.byKey(const Key('homeNextSession')), findsOneWidget);

    server.accountStatus = 200;
    await _returnToApp(tester);

    expect(find.text('Hello, Ali'), findsOneWidget);
    expect(find.byKey(const Key('homeNextSession')), findsOneWidget);
  });

  testWidgets('an open room is left alone until it closes', (tester) async {
    var isRoomOpen = true;
    final server = _Server()..isOffline = true;
    await _startApp(tester, server, overrides: [
      isRoomScreenOpenProvider.overrideWithValue(() => isRoomOpen),
    ]);
    server.isOffline = false;
    await _returnToApp(tester);
    expect(server.accountReads, 1);

    isRoomOpen = false;
    await _sendWorkingRequest(tester, server);
    expect(server.accountReads, 2);
  });

  testWidgets('an account without the terms is held on them after the reload',
      (tester) async {
    final server = _Server()
      ..isOffline = true
      ..account['terms_version'] = null;
    await _startApp(tester, server);
    expect(find.byType(TermsOfUseScreen), findsNothing);

    server.isOffline = false;
    await _returnToApp(tester);

    expect(find.byType(TermsOfUseScreen), findsOneWidget);
  });

  testWidgets('working requests ask for a failing account once in 30 seconds',
      (tester) async {
    final server = _Server()..accountStatus = 503;
    await _startApp(tester, server);
    final atStart = server.accountReads;

    for (var request = 0; request < 5; request++) {
      await _sendWorkingRequest(tester, server);
    }
    expect(server.accountReads, atStart);

    // Time alone asks nothing: there is no polling.
    await tester.pump(const Duration(minutes: 5));
    expect(server.accountReads, atStart);

    await _sendWorkingRequest(tester, server);
    expect(server.accountReads, atStart + 1);
  });

  testWidgets('a known account is not read again', (tester) async {
    final server = _Server();
    await _startApp(tester, server);

    await _sendWorkingRequest(tester, server);
    await _returnToApp(tester);

    expect(server.accountReads, 1);
  });
}

Future<void> _startApp(WidgetTester tester, _Server server,
    {List<Override> overrides = const []}) async {
  tester.view.physicalSize = const Size(900, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      platformLocaleProvider.overrideWithValue(const Locale('en')),
      dioProvider.overrideWithValue(server.dio),
      firebaseAuthProvider.overrideWithValue(_FirebaseAuth()),
      firebaseMessagingProvider.overrideWithValue(_FirebaseMessaging()),
      flutterSecureStorageProvider.overrideWithValue(_Storage()),
      notificationRealtimeClientProvider.overrideWithValue(_NoRealtime()),
      ...overrides,
    ],
    child: const MyApp(),
  ));
  await tester.pumpAndSettle();
}

Future<void> _openCircle(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('homeCircle-circle-1')));
  await tester.pumpAndSettle();
}

Future<void> _sendWorkingRequest(WidgetTester tester, _Server server) async {
  unawaited(server.dio.get<Object?>('/circles'));
  await tester.pumpAndSettle();
}

Future<void> _returnToApp(WidgetTester tester) async {
  for (final state in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
  await tester.pumpAndSettle();
}

/// The API as a signed-in teacher of one circle sees it.
class _Server {
  bool isOffline = false;

  /// What reading the account answers; 200 sends [account].
  int accountStatus = 200;
  int accountReads = 0;

  final account = <String, dynamic>{
    'id': 'teacher-1',
    'firebase_uid': 'firebase-1',
    'display_name': 'Ali',
    'preferred_language': 'en',
    'timezone': 'Africa/Cairo',
    'birth_year': 1990,
    'terms_version': currentTermsVersion,
    'created_at': '2026-01-01T00:00:00Z',
  };

  static const _circle = {
    'id': 'circle-1',
    'name': 'Fajr',
    'invite_code': 'CODE',
    'invite_link': 'https://example.test/CODE',
    'max_capacity': 20,
    'gender_restriction': 'unspecified',
    'language': 'ar',
    'created_at': '2026-01-01T00:00:00Z',
  };

  late final dio = Dio()
    ..interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      if (options.path == '/auth/me') accountReads++;
      if (isOffline) {
        handler.reject(DioException.connectionError(
            requestOptions: options, reason: 'offline'));
        return;
      }
      final body = _answer(options.path);
      final response = Response(
          requestOptions: options,
          statusCode: body is int ? body : 200,
          data: body is int ? null : body);
      if (body is int) {
        handler.reject(
            DioException.badResponse(
                statusCode: body, requestOptions: options, response: response),
            true);
      } else {
        // Other interceptors see the answer, as with a real connection.
        handler.resolve(response, true);
      }
    }));

  static String _inHours(int hours) =>
      DateTime.now().toUtc().add(Duration(hours: hours)).toIso8601String();

  Object _answer(String path) => switch (path) {
        '/auth/me' => accountStatus == 200 ? account : accountStatus,
        '/circles' => {
            'data': [_circle]
          },
        '/calendar/me' => {
            'items': [
              {
                'occurrence_key': 'one',
                'circle_id': 'circle-1',
                'circle_name': 'Fajr',
                'title': 'Review',
                'starts_at': _inHours(1),
                'ends_at': _inHours(2),
                'planning_timezone': 'Africa/Cairo',
                'state': 'scheduled',
              }
            ],
            'warnings': {'warnings': <Object>[]},
          },
        '/circles/circle-1' => _circle,
        '/circles/circle-1/members' => {
            'data': [
              {
                'user_id': 'teacher-1',
                'display_name': 'Ali',
                'role': 'teacher',
                'joined_at': '2026-01-01T00:00:00Z',
              }
            ]
          },
        _ => 404,
      };
}

class _FirebaseAuth extends Fake implements FirebaseAuth {
  @override
  final User currentUser = _FirebaseUser();
}

class _FirebaseUser extends Fake implements User {
  @override
  Future<String?> getIdToken([bool forceRefresh = false]) async => 'token';
}

/// Push is not available, which the app accepts.
class _FirebaseMessaging extends Fake implements FirebaseMessaging {
  @override
  Stream<String> get onTokenRefresh => const Stream.empty();

  @override
  Future<String?> getToken(
          {String? vapidKey, String? serviceWorkerScriptPath}) async =>
      null;

  @override
  Future<NotificationSettings> getNotificationSettings() =>
      throw FirebaseException(plugin: 'messaging');
}

class _Storage extends Fake implements FlutterSecureStorage {
  final _values = {'halaqaty_session_id': 'session-1'};

  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      _values[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      value == null ? _values.remove(key) : _values[key] = value;
}

class _NoRealtime extends Fake implements NotificationRealtimeClient {
  @override
  Stream<NotificationRealtimeEvent> events(NotificationCredentials credentials,
          {Future<NotificationCredentials> Function()? loadCredentials}) =>
      const Stream.empty();
}
