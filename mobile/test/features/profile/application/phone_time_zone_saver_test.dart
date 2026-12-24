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
    await start(_signedIn());

    expect(api.sent, [
      {'timezone': 'Africa/Cairo'}
    ]);
    expect(auth.zone, 'Africa/Cairo');
  });

  test('a sign-in after the app started is served too', () async {
    await start(const AuthState(status: AuthStatus.unauthenticated));
    expect(api.sent, isEmpty);

    auth.become(_signedIn());
    await pumpEventQueue();

    expect(auth.zone, 'Africa/Cairo');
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
    expect(auth.zone, 'Asia/Dubai');
  });

  test('a late reply leaves the next person alone', () async {
    await start(const AuthState(status: AuthStatus.unauthenticated));
    final reply = Completer<void>();
    api.reply = reply.future;
    auth.become(_signedIn());
    await pumpEventQueue();
    auth.become(_signedIn(session: 'session-2', zone: 'Asia/Dubai'));
    reply.complete();
    await pumpEventQueue();

    expect(auth.zone, 'Asia/Dubai');
  });

  test('a failure is quiet and does not repeat in a loop', () async {
    await start(const AuthState(status: AuthStatus.unauthenticated));
    api.isOffline = true;
    auth.become(_signedIn());
    await pumpEventQueue();

    expect(api.sent, hasLength(1));
    expect(auth.zone, 'UTC');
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
  Future<void> reply = Future.value();
  bool isOffline = false;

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
    await reply;
    return ProfileUser(
      id: 'user-1',
      firebaseUid: 'firebase-user',
      fullName: 'Ali Mahmoud',
      displayName: 'Ali',
      bio: null,
      country: 'EG',
      preferredLanguage: 'ar',
      timezone: request.timezone!,
      phone: null,
      createdAt: DateTime.utc(2026),
    );
  }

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

  String? get zone => state.user?.timezone;

  void become(AuthState next) => state = next;

  @override
  void applySavedProfile({required String timezone, int? birthYear}) =>
      state = _signedIn(session: state.sessionId!, zone: timezone);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
