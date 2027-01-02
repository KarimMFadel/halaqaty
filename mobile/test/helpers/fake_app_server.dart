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
import 'package:halaqaty_mobile/features/home/presentation/home_screen.dart';
import 'package:halaqaty_mobile/features/notifications/data/notification_realtime_client.dart';
import 'package:halaqaty_mobile/features/notifications/domain/notification_models.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_screen.dart';
import 'package:halaqaty_mobile/main.dart';

import 'fake_session_media.dart';
import 'fake_session_room.dart';
import 'home_server.dart';

/// Starts the whole app against [server], signed in unless told otherwise.
Future<void> startApp(WidgetTester tester, FakeAppServer server,
    {FakeSignIn? signIn,
    bool hasSession = true,
    Locale phoneLocale = const Locale('en'),
    List<Override> overrides = const []}) async {
  signIn ??= FakeSignIn();
  tester.view.physicalSize = const Size(900, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      platformLocaleProvider.overrideWithValue(phoneLocale),
      dioProvider.overrideWithValue(server.dio),
      firebaseAuthProvider.overrideWithValue(signIn),
      firebaseMessagingProvider.overrideWithValue(_FirebaseMessaging(signIn)),
      flutterSecureStorageProvider
          .overrideWithValue(_Storage(hasSession: hasSession)),
      notificationRealtimeClientProvider.overrideWithValue(_NoRealtime()),
      ...overrides,
    ],
    child: const MyApp(),
  ));
  await tester.pumpAndSettle();
}

/// The room as the app builds it: a changed sign-in state makes a new
/// controller, and the old one ends the call.
Override roomOverride(FakeMicrophoneMedia media) =>
    sessionRoomControllerProvider(roomSessionId).overrideWith((ref) {
      ref.watch(authControllerProvider);
      return fakeRoomController(
          api: FakeRoomApi(),
          media: media,
          permission: FakeMicrophonePermission(),
          realtime: FakeRoomRealtime());
    });

Future<void> openRoom(WidgetTester tester) async {
  unawaited(openSessionRoom(tester.element(find.byType(HomeScreen)),
      const SessionRoomScreen(sessionId: roomSessionId)));
  await tester.pumpAndSettle();
}

Future<void> joinRoom(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('sessionRoomPrimaryAction')));
  await tester.pumpAndSettle();
}

Future<void> leaveRoom(WidgetTester tester, {required bool isJoined}) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
  if (isJoined) {
    await tester.tap(find.byKey(const Key('leaveQuestionLeave')));
    await tester.pumpAndSettle();
  }
  // The room is gone after the last frame, and only then is anything read.
  await tester.pumpAndSettle();
  expect(find.byType(SessionRoomScreen), findsNothing);
}

Future<void> openFirstCircle(WidgetTester tester) async {
  await tester.tap(find.text('Circles'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Fajr'));
  await tester.pumpAndSettle();
}

Future<void> sendWorkingRequest(
    WidgetTester tester, FakeAppServer server) async {
  unawaited(server.dio.get<Object?>('/circles'));
  await tester.pumpAndSettle();
}

Future<void> returnToApp(WidgetTester tester) async {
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
class FakeAppServer {
  bool isOffline = false;

  /// The oldest app build the server names on its answers; null names none.
  String? minAppBuild;

  /// What reading the account answers; 200 sends [account].
  int accountStatus = 200;
  int accountReads = 0;

  /// Holds the next answers about the account open when set.
  Completer<void>? accountGate;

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
    ..interceptors.add(InterceptorsWrapper(onRequest: (options, handler) async {
      if (options.path == '/auth/me') {
        accountReads++;
        await accountGate?.future;
      }
      if (isOffline) {
        handler.reject(DioException.connectionError(
            requestOptions: options, reason: 'offline'));
        return;
      }
      final body = _answer(options.uri.path.split('/api/v1').last);
      final minAppBuild = this.minAppBuild;
      final response = Response(
          requestOptions: options,
          statusCode: body is int ? body : 200,
          headers: Headers.fromMap({
            if (minAppBuild != null) 'X-Halaqaty-Min-App-Build': [minAppBuild],
          }),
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

  Object _answer(String path) => switch (path) {
        '/health' => {'status': 'ok'},
        '/auth/me' => accountStatus == 200 ? account : accountStatus,
        '/circles' => {
            'data': [_circle]
          },
        '/users/me/home' => homeExample('staff-normal'),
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

class FakeSignIn extends Fake implements FirebaseAuth {
  /// Holds the cleanup of the device open when set.
  Completer<void>? securingDevice;

  @override
  late User? currentUser = _FirebaseUser(this);

  /// Thrown when a token is asked for, when set.
  FirebaseAuthException? tokenError;

  final _changes = StreamController<User?>.broadcast();

  @override
  Stream<User?> authStateChanges() async* {
    yield currentUser;
    yield* _changes.stream;
  }

  /// Firebase learned that the sign-in is over, and forgot the person.
  void end() {
    currentUser = null;
    _changes.add(null);
  }

  @override
  Future<void> signOut() async {
    if (currentUser != null) end();
  }
}

class _FirebaseUser extends Fake implements User {
  _FirebaseUser(this._signIn);

  final FakeSignIn _signIn;

  @override
  Future<String?> getIdToken([bool forceRefresh = false]) async {
    if (_signIn.tokenError case final error?) throw error;
    return 'token';
  }
}

/// Push is not available, which the app accepts.
class _FirebaseMessaging extends Fake implements FirebaseMessaging {
  _FirebaseMessaging(this._signIn);

  final FakeSignIn _signIn;

  @override
  Future<void> deleteToken() async => _signIn.securingDevice?.future;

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
  _Storage({required bool hasSession})
      : _values = {if (hasSession) 'halaqaty_session_id': 'session-1'};

  final Map<String, String> _values;

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      _values[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      value == null ? _values.remove(key) : _values[key] = value;

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      _values.remove(key);
}

class _NoRealtime extends Fake implements NotificationRealtimeClient {
  @override
  Stream<NotificationRealtimeEvent> events(NotificationCredentials credentials,
          {Future<NotificationCredentials> Function()? loadCredentials}) =>
      const Stream.empty();
}
