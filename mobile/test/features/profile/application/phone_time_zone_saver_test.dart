import 'dart:async';

import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart' as firebase;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/phone_time_zone.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';
import 'package:halaqaty_mobile/features/profile/application/phone_time_zone_saver.dart';
import 'package:halaqaty_mobile/features/profile/data/profile_api_client.dart';

void main() {
  late _Api api;
  late _User user;
  late _Auth auth;

  Future<void> start(AuthState initial, {String? phone = 'Africa/Cairo'}) {
    api = _Api();
    user = _User();
    auth = _Auth(initial);
    final container = ProviderContainer(overrides: [
      phoneTimeZoneProvider.overrideWith((_) async => phone),
      profileApiClientProvider.overrideWithValue(api),
      firebaseAuthProvider.overrideWithValue(_FirebaseAuth(user)),
      authControllerProvider.overrideWith((_) => auth),
    ]);
    addTearDown(container.dispose);
    container.read(phoneTimeZoneSaverProvider);
    return pumpEventQueue();
  }

  test('an account without a chosen zone gets the phone zone, alone and once',
      () async {
    final signedIn = _signedIn();
    await start(signedIn);

    expect(api.sent, [
      {'timezone': 'Africa/Cairo'}
    ]);
    // A changed auth state would rebuild an open live room or calendar.
    expect(auth.state, same(signedIn));
  });

  test('a sign-in after the app started is served too', () async {
    await start(const AuthState(status: AuthStatus.unauthenticated));
    expect(api.sent, isEmpty);

    auth.become(_signedIn());
    await pumpEventQueue();

    expect(api.sent, hasLength(1));
  });

  for (final (name, state, phone) in [
    ('a chosen zone', _signedIn(zone: 'Asia/Riyadh'), 'Africa/Cairo'),
    ('an incomplete profile', _signedIn(birthYear: null), 'Africa/Cairo'),
    (
      'a user that could not be read',
      const AuthState(status: AuthStatus.authenticated, sessionId: 'session-1'),
      'Africa/Cairo'
    ),
    ('a phone without a zone', _signedIn(), null),
    ('a phone zone that names no place', _signedIn(), 'GMT'),
    ('an unknown phone zone', _signedIn(), 'Africa/Nowhere'),
  ]) {
    test('$name sends nothing', () async {
      await start(state, phone: phone);
      expect(api.sent, isEmpty);
    });
  }

  test('a zone chosen before the request leaves is not overwritten', () async {
    final token = Completer<String>();
    await start(const AuthState(status: AuthStatus.unauthenticated));
    user.token = token.future;
    auth.become(_signedIn());
    await pumpEventQueue();
    auth.become(_signedIn(zone: 'Asia/Dubai'));
    token.complete('token');
    await pumpEventQueue();

    expect(api.sent, isEmpty);
  });

  test('a zone chosen on another device is not overwritten', () async {
    await start(const AuthState(status: AuthStatus.unauthenticated));
    api.storedZone = 'Asia/Dubai';
    auth.become(_signedIn());
    await pumpEventQueue();

    expect(api.sent, isEmpty);
  });

  test('nothing is sent for a session that ended meanwhile', () async {
    await start(const AuthState(status: AuthStatus.unauthenticated));
    final read = Completer<void>();
    api.read = read.future;
    auth.become(_signedIn());
    await pumpEventQueue();
    auth.become(_signedIn(session: 'session-2', zone: 'Asia/Dubai'));
    read.complete();
    await pumpEventQueue();

    expect(api.sent, isEmpty);
  });

  test('a failure is quiet and does not repeat in a loop', () async {
    await start(const AuthState(status: AuthStatus.unauthenticated));
    api.isOffline = true;
    auth.become(_signedIn());
    await pumpEventQueue();

    expect(api.sent, hasLength(1));
  });
}

AuthState _signedIn({
  String session = 'session-1',
  String zone = 'UTC',
  int? birthYear = 1990,
}) =>
    AuthState(
      status: AuthStatus.authenticated,
      sessionId: session,
      user: BackendUser(
        id: 'user-of-$session',
        firebaseUid: 'firebase-user',
        displayName: 'Ali',
        preferredLanguage: 'ar',
        timezone: zone,
        birthYear: birthYear,
        createdAt: DateTime.utc(2026),
      ),
    );

class _Api implements ProfileApiClient {
  final sent = <Map<String, dynamic>>[];
  String storedZone = 'UTC';
  Future<void> read = Future.value();
  bool isOffline = false;

  @override
  Future<ProfileUser> getMe({
    required String firebaseIdToken,
    required String sessionId,
  }) async {
    await read;
    return _profile(storedZone);
  }

  @override
  Future<ProfileUser> updateMe({
    required String firebaseIdToken,
    required String sessionId,
    required UpdateProfileRequest request,
  }) async {
    sent.add(request.toJson());
    if (isOffline) {
      throw DioException(requestOptions: RequestOptions(path: '/auth/me'));
    }
    return _profile(request.timezone!);
  }

  ProfileUser _profile(String zone) => ProfileUser(
        id: 'user-1',
        firebaseUid: 'firebase-user',
        fullName: 'Ali Mahmoud',
        displayName: 'Ali',
        bio: null,
        country: 'EG',
        preferredLanguage: 'ar',
        timezone: zone,
        phone: null,
        createdAt: DateTime.utc(2026),
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _User implements firebase.User {
  Future<String> token = Future.value('token');

  @override
  Future<String?> getIdToken([bool forceRefresh = false]) => token;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FirebaseAuth implements firebase.FirebaseAuth {
  _FirebaseAuth(this.currentUser);

  @override
  final firebase.User? currentUser;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Auth extends StateNotifier<AuthState> implements AuthController {
  _Auth(super.state);

  void become(AuthState next) => state = next;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
