import 'dart:async';

import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart' as firebase;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/app/app_locale_controller.dart';
import 'package:halaqaty_mobile/core/error_text.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/profile/application/profile_controller.dart';
import 'package:halaqaty_mobile/features/profile/data/profile_api_client.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  late _Api api;
  late _User user;
  late _Auth auth;

  ProviderContainer container() {
    api = _Api();
    user = _User();
    auth = _Auth();
    final container = ProviderContainer(overrides: [
      platformLocaleProvider.overrideWithValue(const Locale('ar')),
      profileApiClientProvider.overrideWithValue(api),
      firebaseAuthProvider.overrideWithValue(_FirebaseAuth(user)),
      authControllerProvider.overrideWith((_) => auth),
    ]);
    addTearDown(container.dispose);
    return container;
  }

  /// Asks for English, then leaves the profile screen before the reply.
  Future<bool> saveAndLeave(ProviderContainer container) async {
    final screen = container.listen(profileControllerProvider, (_, __) {});
    final saved = container
        .read(profileControllerProvider.notifier)
        .updateProfile(
            request: const UpdateProfileRequest(preferredLanguage: 'en'));
    await pumpEventQueue();
    screen.close();
    await pumpEventQueue();
    return saved;
  }

  test('a saved language applies after the person has left the screen',
      () async {
    final app = container();
    expect(app.read(appLocaleControllerProvider), const Locale('ar'));
    final saved = saveAndLeave(app);
    await pumpEventQueue();
    api.reply.complete();

    expect(await saved, isTrue);
    expect(app.read(appLocaleControllerProvider), const Locale('en'));
  });

  test('a reply after logout does not change the language', () async {
    final app = container();
    expect(app.read(appLocaleControllerProvider), const Locale('ar'));
    final saved = saveAndLeave(app);
    await pumpEventQueue();
    auth.signOut();
    api.reply.complete();

    await saved;
    expect(app.read(appLocaleControllerProvider), const Locale('ar'));
  });

  for (final isRefused in [false, true]) {
    test(
        'a late reply leaves the next person alone, '
        '${isRefused ? 'refused' : 'saved'}', () async {
      final app = container();
      expect(app.read(appLocaleControllerProvider), const Locale('ar'));
      final saved = saveAndLeave(app);
      await pumpEventQueue();
      auth.signInAsNext();
      isRefused
          ? api.reply.completeError(DioException(
              requestOptions: RequestOptions(path: '/users/me'),
              response: Response<Object?>(
                  requestOptions: RequestOptions(path: '/users/me'),
                  statusCode: 401)))
          : api.reply.complete();

      await saved;
      expect(app.read(appLocaleControllerProvider), const Locale('ar'));
      expect(auth.savedProfiles, 0);
      expect(auth.logouts, 0);
      expect(app.read(profileControllerProvider).profile, isNull);
    });
  }

  test('offline with an expired token asks to check the internet', () async {
    final app = container();
    user.isOffline = true;
    app.listen(profileControllerProvider, (_, __) {});
    final profile = app.read(profileControllerProvider.notifier);
    String shown() =>
        errorText(app.read(profileControllerProvider).errorMessage!,
            rtl: false);
    final offline = errorText(offlineErrorKey, rtl: false);

    await profile.loadProfile();
    expect(shown(), offline);

    final saved = await profile.updateProfile(
        request: const UpdateProfileRequest(preferredLanguage: 'en'));
    expect(saved, isFalse);
    expect(shown(), offline);
  });
}

class _Api implements ProfileApiClient {
  final reply = Completer<void>();

  @override
  Future<ProfileUser> updateMe({
    required String firebaseIdToken,
    required String sessionId,
    required UpdateProfileRequest request,
  }) async {
    await reply.future;
    return ProfileUser(
      id: 'user-1',
      firebaseUid: 'firebase-1',
      fullName: 'Ali Mahmoud',
      displayName: 'Ali',
      bio: null,
      country: 'EG',
      preferredLanguage: request.preferredLanguage!,
      phone: null,
      createdAt: DateTime.utc(2026),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _User implements firebase.User {
  bool isOffline = false;

  @override
  Future<String?> getIdToken([bool forceRefresh = false]) async => isOffline
      ? throw firebase.FirebaseAuthException(code: 'network-request-failed')
      : 'token';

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
  _Auth()
      : super(const AuthState(
            status: AuthStatus.authenticated, sessionId: 'session-1'));

  @override
  Future<void> signOut() async =>
      state = const AuthState(status: AuthStatus.unauthenticated);

  int savedProfiles = 0;
  int logouts = 0;

  void signInAsNext() => state =
      const AuthState(status: AuthStatus.authenticated, sessionId: 'session-2');

  @override
  void applySavedProfile({required String timezone, int? birthYear}) =>
      savedProfiles++;

  @override
  Future<void> logout() async => logouts++;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
