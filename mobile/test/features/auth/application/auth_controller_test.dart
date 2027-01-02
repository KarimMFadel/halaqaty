import 'dart:async';

import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/error_text.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';
import 'package:halaqaty_mobile/features/chat/data/pending_message_store.dart';

class _FakeUser implements User {
  _FakeUser(this.log, {required this.idToken});

  final List<String> log;
  String idToken;
  FirebaseAuthException? idTokenError;

  @override
  Future<String?> getIdToken([bool forceRefresh = false]) async {
    log.add('getIdToken:$idToken');
    if (idTokenError case final error?) throw error;
    return idToken;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeUserCredential implements UserCredential {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFirebaseAuth implements FirebaseAuth {
  _FakeFirebaseAuth(this.log, this.currentUser, {this.signInUser});

  final List<String> log;
  final User? signInUser;
  bool failSignOut = false;

  @override
  User? currentUser;

  final _changes = StreamController<User?>.broadcast();

  /// Starts with the present person, as Firebase does.
  @override
  Stream<User?> authStateChanges() async* {
    yield currentUser;
    yield* _changes.stream;
  }

  /// Firebase learned that the sign-in is over, and forgot the person.
  void endSignIn() {
    currentUser = null;
    _changes.add(null);
  }

  void failStream() => _changes.addError(StateError('stream failed'));

  @override
  Future<UserCredential> createUserWithEmailAndPassword({
    required String email,
    required String password,
  }) =>
      signInWithEmailAndPassword(email: email, password: password);

  @override
  Future<UserCredential> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    log.add('signIn:$email');
    currentUser = signInUser ?? currentUser;
    _changes.add(currentUser);
    return _FakeUserCredential();
  }

  @override
  Future<void> signOut() async {
    log.add('signOut');
    if (failSignOut) throw StateError('Firebase signout failed');
    if (currentUser != null) endSignIn();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFirebaseMessaging implements FirebaseMessaging {
  _FakeFirebaseMessaging(this.log, {String? token}) : currentToken = token;

  final List<String> log;
  final StreamController<String> refreshController =
      StreamController<String>.broadcast();
  String? currentToken;
  Completer<void>? deleteTokenBarrier;
  Completer<void>? getTokenBarrier;
  bool deleteFails = false;
  Object? deleteError;
  bool getFails = false;

  void simulateTokenRefresh(String token) {
    currentToken = token;
    refreshController.add(token);
  }

  @override
  Stream<String> get onTokenRefresh => refreshController.stream;

  @override
  Future<String?> getToken(
      {String? vapidKey, String? serviceWorkerScriptPath}) async {
    log.add('getToken:$currentToken');
    await getTokenBarrier?.future;
    if (getFails) throw StateError('FCM get failed');
    return currentToken;
  }

  @override
  Future<void> deleteToken() async {
    log.add('deleteToken');
    await deleteTokenBarrier?.future;
    if (deleteError case final error?) throw error;
    if (deleteFails) throw StateError('FCM delete failed');
  }

  Future<void> close() => refreshController.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSecureStorage implements FlutterSecureStorage {
  _FakeSecureStorage(this.log);

  final List<String> log;
  final Map<String, String> values = {};
  bool failDraftDelete = false;
  bool failSessionRead = false;
  bool failSessionDelete = false;
  bool failMarkerWrite = false;
  bool failCleanupWrite = false;
  bool failCleanupRead = false;
  Completer<void>? sessionDeleteBarrier;
  Completer<void>? ownerWriteBarrier;

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (failCleanupRead && key == 'halaqaty_local_cleanup_pending') {
      throw StateError('cleanup read failed');
    }
    if (failSessionRead && key == 'halaqaty_session_id') {
      throw StateError('session storage unavailable');
    }
    return values[key];
  }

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
  }) async {
    if (failCleanupWrite && key == 'halaqaty_local_cleanup_pending') {
      throw StateError('cleanup write failed');
    }
    if (failMarkerWrite && key == 'halaqaty_fcm_cleanup_pending') {
      throw StateError('storage unavailable');
    }
    if (key == 'halaqaty_session_owner') await ownerWriteBarrier?.future;
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (key == 'halaqaty_session_id') {
      await sessionDeleteBarrier?.future;
      if (failSessionDelete) throw StateError('session delete failed');
    }
    if (failDraftDelete && key.contains('chat.pending')) {
      throw StateError('draft storage unavailable');
    }
    log.add('storageDelete:$key');
    values.remove(key);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RegisteredFcmToken {
  const _RegisteredFcmToken({
    required this.firebaseIdToken,
    required this.token,
    required this.platform,
  });

  final String firebaseIdToken;
  final String token;
  final String platform;
}

class _FakeAuthApiClient implements AuthApiClient {
  _FakeAuthApiClient(this.log);

  final List<String> log;
  final List<_RegisteredFcmToken> registrations = [];
  int sessionCounter = 0;

  /// When set, every [registerFcmToken] call throws this error.
  DioException? registerError;

  /// When set, [unregisterFcmToken] throws this error.
  DioException? unregisterError;
  Completer<void>? registrationBarrier;
  Completer<void>? logoutBarrier;
  Completer<void>? getMeBarrier;
  DioException? getMeError;

  @override
  Future<BackendUser> getMe({
    required String firebaseIdToken,
    required String sessionId,
  }) async {
    log.add('getMe:$sessionId');
    await getMeBarrier?.future;
    if (getMeError case final error?) throw error;
    return BackendUser(
        termsVersion: currentTermsVersion,
        id: 'restored-user',
        firebaseUid: 'restored-uid',
        preferredLanguage: 'ar',
        createdAt: DateTime(2024));
  }

  /// When set, [createSession] throws this error.
  DioException? createSessionError;

  /// When set, [reactivate] throws this error.
  DioException? reactivateError;

  @override
  Future<BackendSessionResponse> reactivate({
    required String firebaseIdToken,
  }) async {
    log.add('reactivate:$firebaseIdToken');
    if (reactivateError case final error?) throw error;
    return _session();
  }

  @override
  Future<BackendSessionResponse> createSession({
    required String firebaseIdToken,
    CreateSessionRequest? request,
  }) async {
    log.add('createSession:$firebaseIdToken');
    if (createSessionError case final error?) throw error;
    return _session();
  }

  /// The terms version new sessions report; null for an account made
  /// before the terms (OQ-078).
  String? sessionTermsVersion = currentTermsVersion;
  DioException? acceptTermsError;

  @override
  Future<void> acceptTerms({
    required String firebaseIdToken,
    required String sessionId,
    required String version,
  }) async {
    log.add('acceptTerms:$sessionId:$version');
    if (acceptTermsError case final error?) throw error;
  }

  /// When set, [register] and [deleteClosedAccount] throw these errors.
  DioException? registerAccountError;
  DioException? deleteClosedAccountError;

  @override
  Future<BackendSessionResponse> register({
    required String firebaseIdToken,
    required RegisterRequest request,
  }) async {
    if (registerAccountError case final error?) throw error;
    return _session();
  }

  @override
  Future<DateTime> deleteClosedAccount(
      {required String firebaseIdToken}) async {
    log.add('deleteClosedAccount:$firebaseIdToken');
    if (deleteClosedAccountError case final error?) throw error;
    return DateTime.utc(2027, 1, 24, 9);
  }

  BackendSessionResponse _session() {
    sessionCounter++;
    return BackendSessionResponse(
      sessionId: 'session-$sessionCounter',
      expiresAt: DateTime(2030),
      user: BackendUser(
        termsVersion: sessionTermsVersion,
        id: 'user-$sessionCounter',
        firebaseUid: 'uid-$sessionCounter',
        preferredLanguage: 'ar',
        createdAt: DateTime(2024),
      ),
    );
  }

  @override
  Future<void> registerFcmToken({
    required String firebaseIdToken,
    required String sessionId,
    required String token,
    required String platform,
  }) async {
    log.add('registerFcmToken:$firebaseIdToken|$token');
    await registrationBarrier?.future;
    registrations.add(
      _RegisteredFcmToken(
        firebaseIdToken: firebaseIdToken,
        token: token,
        platform: platform,
      ),
    );
    if (registerError case final error?) {
      throw error;
    }
  }

  @override
  Future<void> unregisterFcmToken({
    required String firebaseIdToken,
    required String sessionId,
    required String token,
  }) async {
    log.add('unregisterFcmToken:$firebaseIdToken|$token');
    if (unregisterError case final error?) {
      throw error;
    }
  }

  @override
  Future<void> logout({
    required String firebaseIdToken,
    required String sessionId,
  }) async {
    log.add('logout:$sessionId');
    await logoutBarrier?.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Harness {
  _Harness({
    String? fcmToken = 'fcm-token-1',
    String idToken = 'id-token-1',
    bool restoresSession = false,
  }) {
    user = _FakeUser(log, idToken: idToken);
    messaging = _FakeFirebaseMessaging(log, token: fcmToken);
    auth =
        _FakeFirebaseAuth(log, restoresSession ? user : null, signInUser: user);
    storage = _FakeSecureStorage(log);
    if (restoresSession) storage.values['halaqaty_session_id'] = 'old-session';
    api = _FakeAuthApiClient(log);
    controller = AuthController(
      apiClient: api,
      firebaseAuth: auth,
      firebaseMessaging: messaging,
      secureStorage: storage,
    );
  }

  final List<String> log = [];
  late final _FakeUser user;
  late final _FakeFirebaseAuth auth;
  late final _FakeFirebaseMessaging messaging;
  late final _FakeSecureStorage storage;
  late final _FakeAuthApiClient api;
  late final AuthController controller;

  /// Lets the constructor's `_init()` settle before interacting.
  Future<void> settle() => Future<void>.delayed(Duration.zero);

  Future<void> signIn({String email = 'user@example.com'}) async {
    await controller.signIn(email: email, password: 'password');
  }

  Future<void> dispose() async {
    controller.dispose();
    await messaging.close();
  }
}

DioException _pendingDeletion(DateTime eraseAfter) => DioException(
      requestOptions: RequestOptions(path: '/auth/sessions'),
      response: Response(
        requestOptions: RequestOptions(path: '/auth/sessions'),
        statusCode: 403,
        data: {
          'error': {
            'code': 'ERR_ACCOUNT_PENDING_DELETION',
            'message':
                'account is waiting for deletion; restore it to continue',
          },
          'erase_after': eraseAfter.toUtc().toIso8601String(),
        },
      ),
    );

DioException _backendError({int statusCode = 401}) => DioException(
      requestOptions: RequestOptions(path: '/auth/fcm-token'),
      response: Response(
        requestOptions: RequestOptions(path: '/auth/fcm-token'),
        statusCode: statusCode,
      ),
    );

DioException _closedByStaff({bool isRemembered = false}) => DioException(
      requestOptions: RequestOptions(path: '/auth/sessions'),
      response: Response(
        requestOptions: RequestOptions(path: '/auth/sessions'),
        statusCode: 403,
        data: {
          'error': {
            'code': 'ERR_ACCOUNT_CLOSED_BY_STAFF',
            'message': 'account closed by staff',
          },
          if (!isRemembered) ...{
            'reason': 'threats',
            'explanation': 'A threat to a student',
            'closed_at': '2026-12-24T09:00:00Z',
            'erase_after': null,
            'preferred_language': 'en',
          },
        },
      ),
    );

void main() {
  group('closed by app staff (F-022)', () {
    Future<_Harness> start() async {
      final h = _Harness();
      addTearDown(h.dispose);
      await h.settle();
      return h;
    }

    void expectHeld(_Harness h) {
      final state = h.controller.state;
      expect(state.status, AuthStatus.unauthenticated);
      expect(state.isHeldAtSignIn, isTrue);
      expect(state.errorMessage, isNull);
      expect(h.auth.currentUser, isNotNull);
      expect(h.storage.values['halaqaty_session_id'], isNull);
    }

    test('a refused sign-in or registration says so', () async {
      final h = await start();
      h.api.createSessionError = _backendError();
      await h.signIn();

      expect(h.controller.state.status, AuthStatus.unauthenticated);
      expect(h.controller.state.isLoading, isFalse);
      expect(h.controller.state.errorMessage, 'invalid-credential');

      h.api.registerAccountError = _backendError();
      await h.controller.register(
          email: 'a@example.com',
          password: 'password',
          displayName: 'A',
          preferredLanguage: 'ar');

      expect(h.controller.state.errorMessage, 'invalid-credential');
    });

    test('a sign-in keeps the reason, explanation and date', () async {
      final h = await start();
      h.api.createSessionError = _closedByStaff();
      await h.signIn();

      expectHeld(h);
      final closure = h.controller.state.staffClosure!;
      expect(closure.reason, 'threats');
      expect(closure.explanation, 'A threat to a student');
      expect(closure.closedAt, DateTime.utc(2026, 12, 24, 9));
      expect(closure.eraseAfter, isNull);
      expect(closure.preferredLanguage, 'en');
    });

    test('a registration with a remembered email has no reason', () async {
      final h = await start();
      h.api.registerAccountError = _closedByStaff(isRemembered: true);
      await h.controller.register(
          email: 'a@example.com',
          password: 'password',
          displayName: 'A',
          preferredLanguage: 'ar');

      expectHeld(h);
      expect(h.controller.state.staffClosure!.isEmailOnly, isTrue);
    });

    test('a refused restore replaces the restore choice', () async {
      final h = await start();
      h.api
        ..createSessionError = _pendingDeletion(DateTime.utc(2027, 1, 19))
        ..reactivateError = _closedByStaff();
      await h.signIn();
      await h.controller.restoreAccount();

      expectHeld(h);
      expect(h.controller.state.accountReturn, isNull);
      expect(h.controller.state.staffClosure!.reason, 'threats');
    });

    test('deletion keeps the closure and stores the date once', () async {
      final h = await start();
      h.api
        ..createSessionError = _closedByStaff()
        ..deleteClosedAccountError = _backendError(statusCode: 500);
      await h.signIn();

      await h.controller.requestClosedAccountDeletion();
      expect(h.controller.state.staffClosure!.problem,
          AccountReturnProblem.tryAgain);

      h.api.deleteClosedAccountError = null;
      await h.controller.requestClosedAccountDeletion();
      final closure = h.controller.state.staffClosure!;
      expect(closure.eraseAfter, DateTime.utc(2027, 1, 24, 9));
      expect(closure.reason, 'threats');
      expect(closure.problem, isNull);

      await h.controller.requestClosedAccountDeletion();
      expect(h.log.where((entry) => entry.startsWith('deleteClosedAccount')),
          hasLength(2));
    });

    test('deletion after an old sign-in asks for a new one', () async {
      final h = await start();
      h.api
        ..createSessionError = _closedByStaff()
        ..deleteClosedAccountError = _backendError(statusCode: 401);
      await h.signIn();
      await h.controller.requestClosedAccountDeletion();

      expectHeld(h);
      expect(h.controller.state.staffClosure!.problem,
          AccountReturnProblem.refused);
    });

    test('signing out clears the closure', () async {
      final h = await start();
      h.api.createSessionError = _closedByStaff();
      await h.signIn();
      await h.controller.leaveAccountReturn();

      expect(h.controller.state.isHeldAtSignIn, isFalse);
      expect(h.log, contains('signOut'));
    });
  });

  group('terms of use (OQ-078)', () {
    test('an account without the current terms is held, and accepting opens it',
        () async {
      final harness = _Harness();
      addTearDown(harness.dispose);
      harness.api.sessionTermsVersion = null;
      await harness.settle();
      await harness.signIn();
      expect(harness.controller.state.needsTermsAcceptance, isTrue);

      expect(await harness.controller.acceptTerms(), TermsAcceptance.accepted);

      expect(
          harness.log, contains('acceptTerms:session-1:$currentTermsVersion'));
      expect(harness.controller.state.user?.termsVersion, currentTermsVersion);
      expect(harness.controller.state.needsTermsAcceptance, isFalse);
    });

    test('a failed acceptance changes nothing', () async {
      final harness = _Harness();
      addTearDown(harness.dispose);
      harness.api
        ..sessionTermsVersion = '2020-01-01'
        ..acceptTermsError = _backendError(statusCode: 500);
      await harness.settle();
      await harness.signIn();

      expect(await harness.controller.acceptTerms(), TermsAcceptance.failed);

      expect(harness.controller.state.user?.termsVersion, '2020-01-01');
      expect(harness.controller.state.needsTermsAcceptance, isTrue);
    });

    for (final (code, result) in [
      ('ERR_TERMS_VERSION_UNKNOWN', TermsAcceptance.outdatedApp),
      ('ERR_VALIDATION_FAILED', TermsAcceptance.failed),
    ]) {
      test('422 $code answers $result', () async {
        final harness = _Harness();
        addTearDown(harness.dispose);
        final request = RequestOptions(path: '/auth/me/terms');
        harness.api
          ..sessionTermsVersion = null
          ..acceptTermsError = DioException(
            requestOptions: request,
            response: Response(
              requestOptions: request,
              statusCode: 422,
              data: <String, dynamic>{
                'error': <String, dynamic>{'code': code},
              },
            ),
          );
        await harness.settle();
        await harness.signIn();

        expect(await harness.controller.acceptTerms(), result);
        expect(harness.controller.state.needsTermsAcceptance, isTrue);
      });
    }

    test('the server field is read, and an older version needs acceptance', () {
      BackendUser parse(Object? version) => BackendUser.fromJson({
            'id': 'u',
            'firebase_uid': 'f',
            'preferred_language': 'ar',
            'created_at': '2026-12-23T00:00:00Z',
            if (version != null) 'terms_version': version,
          });
      expect(parse(null).needsTermsAcceptance, isTrue);
      expect(parse('2020-01-01').needsTermsAcceptance, isTrue);
      expect(parse(currentTermsVersion).termsVersion, currentTermsVersion);
      expect(parse(currentTermsVersion).needsTermsAcceptance, isFalse);
    });
  });

  group('account return', () {
    final eraseAfter = DateTime.utc(2027, 1, 19, 9, 30);

    Future<_Harness> signedInToAClosedAccount() async {
      final h = _Harness();
      await h.settle();
      h.api.createSessionError = _pendingDeletion(eraseAfter);
      await h.signIn();
      return h;
    }

    test('a sign-in to an account waiting for erasure keeps Firebase and asks',
        () async {
      final h = await signedInToAClosedAccount();
      addTearDown(h.dispose);

      expect(h.controller.state.status, AuthStatus.unauthenticated);
      expect(h.controller.state.accountReturn?.eraseAfter, eraseAfter);
      expect(h.controller.state.errorMessage, isNull);
      expect(h.auth.currentUser, isNotNull);
      expect(h.log, isNot(contains('signOut')));
      expect(h.storage.values['halaqaty_session_id'], isNull);
    });

    test('restoring stores the session but waits for Continue', () async {
      final h = await signedInToAClosedAccount();
      addTearDown(h.dispose);

      await h.controller.restoreAccount();

      expect(h.log, contains('reactivate:id-token-1'));
      expect(h.controller.state.status, AuthStatus.unauthenticated);
      expect(h.controller.state.accountReturn?.restored, isTrue);
      expect(h.storage.values['halaqaty_session_id'], 'session-1');
      expect(h.api.registrations, isEmpty);

      await h.controller.finishAccountReturn();

      expect(h.controller.state.status, AuthStatus.authenticated);
      expect(h.controller.state.sessionId, 'session-1');
      expect(h.controller.state.accountReturn, isNull);
      expect(h.api.registrations, hasLength(1));
    });

    test('a refused restore keeps the sign-in and the date', () async {
      for (final status in [401, 409]) {
        final h = await signedInToAClosedAccount();
        h.api.reactivateError = _backendError(statusCode: status);

        await h.controller.restoreAccount();

        final back = h.controller.state.accountReturn;
        expect(back?.problem, AccountReturnProblem.refused, reason: '$status');
        expect(back?.eraseAfter, eraseAfter);
        expect(back?.isRestoring, isFalse);
        expect(h.controller.state.status, AuthStatus.unauthenticated);
        expect(h.storage.values['halaqaty_session_id'], isNull);
        await h.dispose();
      }
    });

    test('a restore that fails on the way asks to try again', () async {
      final h = await signedInToAClosedAccount();
      addTearDown(h.dispose);
      h.api.reactivateError = DioException(
        requestOptions: RequestOptions(path: '/auth/reactivation'),
        type: DioExceptionType.connectionError,
      );
      await h.controller.restoreAccount();
      expect(h.controller.state.accountReturn?.problem,
          AccountReturnProblem.offline);

      h.api.reactivateError = _backendError(statusCode: 503);
      await h.controller.restoreAccount();
      expect(h.controller.state.accountReturn?.problem,
          AccountReturnProblem.tryAgain);

      h.api.reactivateError = null;
      await h.controller.restoreAccount();
      expect(h.controller.state.accountReturn?.restored, isTrue);
      expect(h.controller.state.accountReturn?.problem, isNull);
    });

    test('signing out instead leaves nothing behind', () async {
      final h = await signedInToAClosedAccount();
      addTearDown(h.dispose);

      await h.controller.leaveAccountReturn();

      expect(h.log, contains('signOut'));
      expect(h.log, isNot(contains('reactivate:id-token-1')));
      expect(h.controller.state.accountReturn, isNull);
      expect(h.controller.state.status, AuthStatus.unauthenticated);
    });

    test('an open account signs in as before', () async {
      final h = _Harness();
      addTearDown(h.dispose);
      await h.settle();
      await h.signIn();
      expect(h.controller.state.status, AuthStatus.authenticated);
      expect(h.controller.state.accountReturn, isNull);
    });
  });

  group('profile completion (OQ-069, ADR-040)', () {
    test('the user reads the year of birth from the server', () {
      final json = {
        'id': 'user-1',
        'firebase_uid': 'uid-1',
        'preferred_language': 'ar',
        'created_at': '2026-01-01T00:00:00Z',
      };
      expect(BackendUser.fromJson(json).needsProfileCompletion, isTrue);
      final completed = BackendUser.fromJson({...json, 'birth_year': 1995});
      expect(completed.birthYear, 1995);
      expect(completed.needsProfileCompletion, isFalse);
    });

    test(
        'a sign-in without a date of birth needs the profile until it is saved',
        () async {
      final h = _Harness();
      addTearDown(h.dispose);
      await h.settle();
      expect(h.controller.state.needsProfileCompletion, isFalse);

      await h.signIn();
      expect(h.controller.state.needsProfileCompletion, isTrue);

      h.controller.applySavedProfile(timezone: 'Africa/Cairo', birthYear: 1995);
      expect(h.controller.state.needsProfileCompletion, isFalse);
      expect(h.controller.state.user?.birthYear, 1995);
      expect(h.controller.state.user?.timezone, 'Africa/Cairo');

      // A later save that carries no year keeps the stored one.
      h.controller.applySavedProfile(timezone: 'UTC');
      expect(h.controller.state.user?.birthYear, 1995);
      expect(h.controller.state.needsProfileCompletion, isFalse);
    });
  });

  test('restored session rejects queued sign in and registration', () async {
    final log = <String>[];
    final messaging = _FakeFirebaseMessaging(log, token: 'fcm-token-a');
    final storage = _FakeSecureStorage(log)
      ..values['halaqaty_session_id'] = 'session-a';
    final api = _FakeAuthApiClient(log)..getMeBarrier = Completer<void>();
    final controller = AuthController(
        apiClient: api,
        firebaseAuth: _FakeFirebaseAuth(log, _FakeUser(log, idToken: 'token')),
        firebaseMessaging: messaging,
        secureStorage: storage);
    addTearDown(() async {
      controller.dispose();
      await messaging.close();
    });
    await Future<void>.delayed(Duration.zero);
    expect(log, contains('getMe:session-a'));
    final signIn =
        controller.signIn(email: 'second@example.com', password: 'password');
    final register = controller.register(
        email: 'third@example.com',
        password: 'password',
        displayName: 'Third',
        preferredLanguage: 'en');
    await Future<void>.delayed(Duration.zero);
    expect(log, isNot(contains('signIn:second@example.com')));
    api.getMeBarrier!.complete();
    await Future.wait([signIn, register]);
    expect(controller.state.sessionId, 'session-a');
    expect(controller.state.errorMessage,
        'Sign out before using another account.');
    expect(storage.values['halaqaty_session_id'], 'session-a');
    expect(log, isNot(contains('signIn:second@example.com')));
    expect(log.where((entry) => entry.startsWith('createSession:')), isEmpty);
    expect(api.registrations, hasLength(1));
    expect(log.where((entry) => entry.startsWith('logout:')), isEmpty);
    expect(
        log.where((entry) => entry.startsWith('unregisterFcmToken:')), isEmpty);
  });

  test('failed restoration does not block a later sign in', () async {
    final log = <String>[];
    final messaging = _FakeFirebaseMessaging(log);
    final storage = _FakeSecureStorage(log)..failSessionRead = true;
    final api = _FakeAuthApiClient(log);
    final controller = AuthController(
        apiClient: api,
        firebaseAuth: _FakeFirebaseAuth(log, _FakeUser(log, idToken: 'token')),
        firebaseMessaging: messaging,
        secureStorage: storage);
    addTearDown(() async {
      controller.dispose();
      await messaging.close();
    });
    await Future<void>.delayed(Duration.zero);
    expect(controller.state.status, AuthStatus.unauthenticated);
    await controller.signIn(email: 'second@example.com', password: 'password');
    expect(controller.state.sessionId, 'session-1');
  });
  test(
    'token refresh re-registers with the Firebase ID token as bearer and the '
    'FCM token as the device token',
    () async {
      final harness = _Harness(fcmToken: 'fcm-token-old');
      addTearDown(harness.dispose);
      await harness.settle();
      await harness.signIn();

      expect(harness.api.registrations, hasLength(1));
      harness.api.registrations.clear();
      harness.log.clear();

      harness.messaging.simulateTokenRefresh('fcm-token-new');
      // Allow the stream listener and the async registration to complete.
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(harness.api.registrations, hasLength(1));
      final registration = harness.api.registrations.single;
      expect(registration.firebaseIdToken, 'id-token-1');
      expect(registration.token, 'fcm-token-new');
      expect(registration.firebaseIdToken, isNot(registration.token));
      expect(registration.platform, 'android');
      expect(harness.log, contains('getIdToken:id-token-1'));
      expect(harness.log, contains('getToken:fcm-token-new'));
    },
  );

  test(
    'failed refresh re-registration is swallowed without touching auth state',
    () async {
      final harness = _Harness();
      addTearDown(harness.dispose);
      await harness.settle();
      await harness.signIn();
      final sessionId = harness.controller.state.sessionId;
      harness.api.registerError = _backendError();

      harness.messaging.simulateTokenRefresh('fcm-token-new');
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(harness.api.registrations, hasLength(2));
      expect(harness.controller.state.status, AuthStatus.authenticated);
      expect(harness.controller.state.sessionId, sessionId);
      expect(harness.controller.state.errorMessage, isNull);
      expect(harness.log, isNot(contains('signOut')));
    },
  );

  test(
      'logout unregisters the current FCM token before deleteToken and local '
      'sign-out', () async {
    final harness = _Harness(fcmToken: 'fcm-token-logout');
    addTearDown(harness.dispose);
    await harness.settle();
    await harness.signIn();
    harness.log.clear();

    await harness.controller.signOut();

    final unregisterIndex = harness.log.indexOf(
      'unregisterFcmToken:id-token-1|fcm-token-logout',
    );
    final deleteTokenIndex = harness.log.indexOf('deleteToken');
    final signOutIndex = harness.log.indexOf('signOut');
    expect(unregisterIndex, isNonNegative);
    expect(deleteTokenIndex, greaterThan(unregisterIndex));
    expect(signOutIndex, greaterThan(deleteTokenIndex));
    expect(harness.controller.state.status, AuthStatus.unauthenticated);
    expect(harness.controller.state.sessionId, isNull);
    expect(harness.storage.values, isNot(contains('halaqaty_session_id')));
  });

  test('sign in waits for backend logout to finish', () async {
    final harness = _Harness(fcmToken: null);
    addTearDown(harness.dispose);
    await harness.settle();
    await harness.signIn();
    harness.api.logoutBarrier = Completer<void>();
    final logout = harness.controller.signOut();
    await harness.settle();
    final signIn = harness.signIn(email: 'second@example.com');
    await harness.settle();
    expect(harness.log, isNot(contains('signIn:second@example.com')));
    harness.api.logoutBarrier!.complete();
    await logout;
    await signIn;
    expect(harness.controller.state.sessionId, 'session-2');
    expect(harness.storage.values['halaqaty_session_id'], 'session-2');
    expect(harness.log.indexOf('signOut'),
        lessThan(harness.log.indexOf('signIn:second@example.com')));
  });

  test('sign in waits for an in-progress local logout cleanup', () async {
    final harness = _Harness(fcmToken: null);
    addTearDown(harness.dispose);
    await harness.settle();
    await harness.signIn();
    harness.storage.sessionDeleteBarrier = Completer<void>();
    final logout = harness.controller.signOut();
    await harness.settle();
    final signIn = harness.signIn(email: 'second@example.com');
    await harness.settle();
    expect(harness.log, isNot(contains('signIn:second@example.com')));
    harness.storage.sessionDeleteBarrier!.complete();
    await logout;
    await signIn;
    expect(harness.controller.state.sessionId, 'session-2');
    expect(harness.storage.values['halaqaty_session_id'], 'session-2');
  });

  test('sign in waits for an in-flight device token deletion', () async {
    final harness = _Harness();
    addTearDown(harness.dispose);
    await harness.settle();
    await harness.signIn();
    harness.messaging.deleteTokenBarrier = Completer<void>();
    final logout = harness.controller.signOut();
    await harness.settle();
    expect(harness.log, contains('deleteToken'));
    final signIn = harness.signIn(email: 'second@example.com');
    await harness.settle();
    expect(harness.log, isNot(contains('signIn:second@example.com')));
    harness.messaging.deleteTokenBarrier!.complete();
    await logout;
    await signIn;
    expect(harness.controller.state.sessionId, 'session-2');
    expect(harness.api.registrations, hasLength(2));
  });

  test('overlapping logouts cannot bypass token removal before sign in',
      () async {
    final harness = _Harness();
    addTearDown(harness.dispose);
    await harness.settle();
    await harness.signIn();
    final firstDeletion = Completer<void>();
    harness.messaging.deleteTokenBarrier = firstDeletion;
    final first = harness.controller.signOut();
    await harness.settle();
    final secondDeletion = Completer<void>();
    harness.messaging.deleteTokenBarrier = secondDeletion;
    final second = harness.controller.signOut();
    await harness.settle();
    final signIn = harness.signIn(email: 'second@example.com');
    secondDeletion.complete();
    await harness.settle();
    expect(harness.log, isNot(contains('signIn:second@example.com')));
    firstDeletion.complete();
    await Future.wait([first, second, signIn]);
    expect(harness.controller.state.sessionId, 'session-2');
    expect(harness.log.where((entry) => entry == 'deleteToken'), hasLength(1));
  });

  test('logout waits for an in-flight token registration before unregistering',
      () async {
    final harness = _Harness();
    addTearDown(harness.dispose);
    await harness.settle();
    await harness.signIn();
    harness.log.clear();
    harness.api.registrationBarrier = Completer<void>();
    final registration = harness.controller.registerCurrentFcmToken();
    await harness.settle();
    final logout = harness.controller.signOut();
    await harness.settle();
    expect(
        harness.log.where((entry) => entry.startsWith('unregisterFcmToken:')),
        isEmpty);
    final signIn = harness.signIn(email: 'second@example.com');
    await harness.settle();
    expect(harness.log, isNot(contains('signIn:second@example.com')));
    harness.api.registrationBarrier!.complete();
    await Future.wait([registration, logout, signIn]);
    expect(harness.log, contains('unregisterFcmToken:id-token-1|fcm-token-1'));
    expect(harness.log, contains('logout:session-1'));
    expect(harness.controller.state.sessionId, 'session-2');
  });

  test('draft cleanup failure still clears the local session', () async {
    final harness = _Harness();
    addTearDown(harness.dispose);
    await harness.settle();
    await harness.signIn();
    harness.storage.failDraftDelete = true;
    await harness.controller.signOut();
    expect(harness.controller.state.errorMessage, authLocalCleanupError);
    harness.storage.failDraftDelete = false;
    await harness.controller.signOut();
    expect(harness.controller.state.errorMessage, isNull);
    expect(harness.controller.state.status, AuthStatus.unauthenticated);
    expect(harness.storage.values, isNot(contains('halaqaty_session_id')));
    expect(harness.log, contains('signOut'));
  });

  test(
    'logout clears the pending chat drafts of the signed-in account',
    () async {
      final harness = _Harness();
      addTearDown(harness.dispose);
      await harness.settle();
      await harness.signIn();
      final drafts = PendingMessageStore(harness.storage, userId: 'user-1');
      await drafts.save(
        const PendingMessageEnvelope(
          idempotencyKey: 'draft',
          circleId: 'circle',
          content: 'draft',
        ),
      );

      await harness.controller.signOut();

      expect(await drafts.loadAll(), isEmpty);
    },
  );

  test(
      'session storage cleanup failure is visible and retryable before another sign-in',
      () async {
    final harness = _Harness();
    addTearDown(harness.dispose);
    await harness.settle();
    await harness.signIn();
    harness.storage.failSessionDelete = true;
    await harness.controller.signOut();
    expect(harness.controller.state.status, AuthStatus.unauthenticated);
    expect(harness.controller.state.errorMessage, authLocalCleanupError);
    await harness.signIn(email: 'other@example.com');
    expect(harness.log, isNot(contains('signIn:other@example.com')));
    harness.storage.failSessionDelete = false;
    await harness.controller.signOut();
    expect(harness.controller.state.errorMessage, isNull);
    await harness.signIn(email: 'other@example.com');
    expect(harness.log, contains('signIn:other@example.com'));
  });

  test(
      'restart replays failed local session and Firebase cleanup before restoration',
      () async {
    final harness = _Harness();
    await harness.settle();
    await harness.signIn();
    harness.storage.failSessionDelete = true;
    harness.auth.failSignOut = true;
    await harness.controller.signOut();
    harness.controller.dispose();
    final restarted = AuthController(
        apiClient: harness.api,
        firebaseAuth: harness.auth,
        firebaseMessaging: harness.messaging,
        secureStorage: harness.storage);
    addTearDown(() async {
      restarted.dispose();
      await harness.messaging.close();
    });
    await harness.settle();
    expect(restarted.state.status, AuthStatus.unauthenticated);
    expect(restarted.state.errorMessage, authLocalCleanupError);
    harness.storage.failSessionDelete = false;
    harness.auth.failSignOut = false;
    await restarted.signOut();
    expect(restarted.state.errorMessage, isNull);
  });

  test('restart retries failed draft cleanup using the original account',
      () async {
    final harness = _Harness();
    await harness.settle();
    await harness.signIn();
    final drafts = PendingMessageStore(harness.storage, userId: 'user-1');
    await drafts.save(const PendingMessageEnvelope(
        idempotencyKey: 'draft', circleId: 'circle', content: 'text'));
    harness.storage.failDraftDelete = true;
    await harness.controller.signOut();
    harness.controller.dispose();
    final restarted = AuthController(
        apiClient: harness.api,
        firebaseAuth: harness.auth,
        firebaseMessaging: harness.messaging,
        secureStorage: harness.storage);
    addTearDown(() async {
      restarted.dispose();
      await harness.messaging.close();
    });
    await harness.settle();
    expect(restarted.state.errorMessage, authLocalCleanupError);
    harness.storage.failDraftDelete = false;
    await restarted.signOut();
    expect(await drafts.loadAll(), isEmpty);
  });

  for (final unauthorized in [true, false]) {
    test(
        unauthorized
            ? 'restored 401 clears account drafts'
            : 'offline restored logout clears account drafts', () async {
      final harness = _Harness();
      await harness.settle();
      await harness.signIn();
      final drafts = PendingMessageStore(harness.storage, userId: 'user-1');
      await drafts.save(const PendingMessageEnvelope(
          idempotencyKey: 'draft', circleId: 'circle', content: 'text'));
      harness.controller.dispose();
      harness.api.getMeError = unauthorized
          ? _backendError()
          : DioException(
              requestOptions: RequestOptions(path: '/auth/me'),
              type: DioExceptionType.connectionError);
      final restarted = AuthController(
          apiClient: harness.api,
          firebaseAuth: harness.auth,
          firebaseMessaging: harness.messaging,
          secureStorage: harness.storage);
      addTearDown(() async {
        restarted.dispose();
        await harness.messaging.close();
      });
      await Future<void>.delayed(const Duration(milliseconds: 30));
      if (!unauthorized) await restarted.signOut();
      expect(restarted.state.status, AuthStatus.unauthenticated);
      expect(await drafts.loadAll(), isEmpty);
    });
  }

  test(
      'legacy unauthorized session signs out without deleting other account drafts',
      () async {
    final log = <String>[];
    final storage = _FakeSecureStorage(log)
      ..values['halaqaty_session_id'] = 'old-session';
    final drafts = PendingMessageStore(storage, userId: 'other-user');
    await drafts.save(const PendingMessageEnvelope(
        idempotencyKey: 'other-draft', circleId: 'circle', content: 'keep'));
    final messaging = _FakeFirebaseMessaging(log, token: 'old-token');
    final controller = AuthController(
        apiClient: _FakeAuthApiClient(log)..getMeError = _backendError(),
        firebaseAuth: _FakeFirebaseAuth(log, _FakeUser(log, idToken: 'id')),
        firebaseMessaging: messaging,
        secureStorage: storage);
    addTearDown(() async {
      controller.dispose();
      await messaging.close();
    });
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(controller.state.status, AuthStatus.unauthenticated);
    expect(controller.state.errorMessage, sessionMissingErrorKey);
    expect(log, contains('signOut'));
    expect(storage.values, isNot(contains('halaqaty_session_id')));
    expect((await drafts.loadAll()).single.content, 'keep');
  });

  test('restoration rejects a definite backend 401', () async {
    final log = <String>[];
    final storage = _FakeSecureStorage(log)
      ..values['halaqaty_session_id'] = 'old-session'
      ..values['halaqaty_session_owner'] = 'old-user';
    final messaging = _FakeFirebaseMessaging(log, token: 'old-token');
    final api = _FakeAuthApiClient(log)..getMeError = _backendError();
    final controller = AuthController(
        apiClient: api,
        firebaseAuth: _FakeFirebaseAuth(log, _FakeUser(log, idToken: 'id')),
        firebaseMessaging: messaging,
        secureStorage: storage);
    addTearDown(() async {
      controller.dispose();
      await messaging.close();
    });
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(controller.state.status, AuthStatus.unauthenticated);
  });

  test('legacy cleanup retries after restart without deleting drafts',
      () async {
    final log = <String>[];
    final storage = _FakeSecureStorage(log)
      ..values['halaqaty_session_id'] = 'old-session';
    final drafts = PendingMessageStore(storage, userId: 'other-user');
    await drafts.save(const PendingMessageEnvelope(
        idempotencyKey: 'draft', circleId: 'circle', content: 'keep'));
    final messaging = _FakeFirebaseMessaging(log, token: 'old-token');
    final auth = _FakeFirebaseAuth(log, _FakeUser(log, idToken: 'id'))
      ..failSignOut = true;
    final api = _FakeAuthApiClient(log)..getMeError = _backendError();
    final controller = AuthController(
        apiClient: api,
        firebaseAuth: auth,
        firebaseMessaging: messaging,
        secureStorage: storage);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(controller.state.errorMessage, authLocalCleanupError);
    expect(storage.values['halaqaty_local_cleanup_pending'], 'none');
    controller.dispose();

    auth.failSignOut = false;
    final restarted = AuthController(
        apiClient: api,
        firebaseAuth: auth,
        firebaseMessaging: messaging,
        secureStorage: storage);
    addTearDown(() async {
      restarted.dispose();
      await messaging.close();
    });
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(restarted.state.status, AuthStatus.unauthenticated);
    expect(restarted.state.errorMessage, isNull);
    expect(storage.values, isNot(contains('halaqaty_local_cleanup_pending')));
    expect((await drafts.loadAll()).single.content, 'keep');
  });

  test('legacy cleanup marker write failure blocks sign out until retry',
      () async {
    final log = <String>[];
    final storage = _FakeSecureStorage(log)
      ..values['halaqaty_session_id'] = 'old-session'
      ..failCleanupWrite = true;
    final drafts = PendingMessageStore(storage, userId: 'other-user');
    await drafts.save(const PendingMessageEnvelope(
        idempotencyKey: 'draft', circleId: 'circle', content: 'keep'));
    final messaging = _FakeFirebaseMessaging(log, token: 'old-token');
    final controller = AuthController(
        apiClient: _FakeAuthApiClient(log)..getMeError = _backendError(),
        firebaseAuth: _FakeFirebaseAuth(log, _FakeUser(log, idToken: 'id')),
        firebaseMessaging: messaging,
        secureStorage: storage);
    addTearDown(() async {
      controller.dispose();
      await messaging.close();
    });
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(controller.state.status, AuthStatus.authenticated);
    expect(controller.state.errorMessage, authLocalCleanupError);
    expect(log, isNot(contains('signOut')));
    storage.failCleanupWrite = false;
    await controller.signOut();
    expect(controller.state.status, AuthStatus.unauthenticated);
    expect((await drafts.loadAll()).single.content, 'keep');
  });

  test('confirmed account closure reports Firebase signout failure and retries',
      () async {
    final harness = _Harness();
    addTearDown(harness.dispose);
    await harness.settle();
    await harness.signIn();
    harness.auth.failSignOut = true;
    await harness.controller.clearClosedAccountSession('session-1');
    expect(harness.controller.state.status, AuthStatus.unauthenticated);
    expect(harness.controller.state.errorMessage, authLocalCleanupError);
    harness.auth.failSignOut = false;
    await harness.controller.signOut();
    expect(harness.controller.state.errorMessage, isNull);
  });

  test('token cleanup failures still revoke the backend session', () async {
    for (final failDelete in [false, true]) {
      final harness = _Harness(fcmToken: 'fcm-token');
      addTearDown(harness.dispose);
      await harness.settle();
      await harness.signIn();
      if (failDelete) {
        harness.messaging.deleteFails = true;
      } else {
        harness.api.unregisterError = _backendError(statusCode: 500);
      }
      await harness.controller.signOut();
      expect(harness.log, contains('logout:session-1'));
      expect(harness.log, contains('signOut'));
    }
  });

  test('failed FCM lookup and deletion cannot permit a later account switch',
      () async {
    final harness = _Harness();
    addTearDown(harness.dispose);
    await harness.settle();
    await harness.signIn();
    harness.messaging.getFails = true;
    harness.messaging.deleteFails = true;
    await harness.controller.signOut();
    expect(harness.log, contains('logout:session-1'));
    expect(harness.log, contains('signOut'));
    await harness.signIn(email: 'other@example.com');
    expect(harness.log, isNot(contains('signIn:other@example.com')));
    expect(harness.controller.state.status, AuthStatus.unauthenticated);
  });

  test('failed unregister and deletion block sign-in after controller restart',
      () async {
    final harness = _Harness();
    await harness.settle();
    await harness.signIn();
    harness.api.unregisterError = _backendError(statusCode: 500);
    harness.messaging.deleteFails = true;
    await harness.controller.signOut();
    expect(harness.log, contains('logout:session-1'));
    harness.controller.dispose();
    final next = AuthController(
        apiClient: harness.api,
        firebaseAuth: harness.auth,
        firebaseMessaging: harness.messaging,
        secureStorage: harness.storage);
    addTearDown(() async {
      next.dispose();
      await harness.messaging.close();
    });
    await harness.settle();
    await next.signIn(email: 'other@example.com', password: 'password');
    expect(harness.log, isNot(contains('signIn:other@example.com')));
    expect(next.state.status, AuthStatus.unauthenticated);
    harness.messaging.deleteFails = false;
    await next.signIn(email: 'other@example.com', password: 'password');
    expect(harness.log, contains('signIn:other@example.com'));
  });

  test(
      'Firebase user without stored session requires cleanup before account switch',
      () async {
    final log = <String>[];
    final messaging = _FakeFirebaseMessaging(log, token: 'old-token')
      ..deleteFails = true;
    final controller = AuthController(
        apiClient: _FakeAuthApiClient(log),
        firebaseAuth:
            _FakeFirebaseAuth(log, _FakeUser(log, idToken: 'old-id-token')),
        firebaseMessaging: messaging,
        secureStorage: _FakeSecureStorage(log));
    addTearDown(() async {
      controller.dispose();
      await messaging.close();
    });
    await Future<void>.delayed(Duration.zero);
    await controller.signIn(email: 'other@example.com', password: 'password');
    expect(log, isNot(contains('signIn:other@example.com')));
    messaging.deleteFails = false;
    await controller.signIn(email: 'other@example.com', password: 'password');
    expect(log, contains('signIn:other@example.com'));
  });

  test('stored session without Firebase user requires token cleanup', () async {
    final log = <String>[];
    final storage = _FakeSecureStorage(log)
      ..values['halaqaty_session_id'] = 'old-session';
    final messaging = _FakeFirebaseMessaging(log, token: 'old-token')
      ..deleteFails = true;
    final controller = AuthController(
        apiClient: _FakeAuthApiClient(log),
        firebaseAuth: _FakeFirebaseAuth(log, null),
        firebaseMessaging: messaging,
        secureStorage: storage);
    addTearDown(() async {
      controller.dispose();
      await messaging.close();
    });
    await Future<void>.delayed(Duration.zero);
    await controller.signIn(email: 'other@example.com', password: 'password');
    expect(log, isNot(contains('signIn:other@example.com')));
  });

  test('legacy restoration read failure blocks account switch after restart',
      () async {
    final log = <String>[];
    final storage = _FakeSecureStorage(log)..failSessionRead = true;
    final messaging = _FakeFirebaseMessaging(log, token: 'old-token')
      ..deleteFails = true;
    final auth = _FakeFirebaseAuth(log, _FakeUser(log, idToken: 'id-token'));
    final controller = AuthController(
        apiClient: _FakeAuthApiClient(log),
        firebaseAuth: auth,
        firebaseMessaging: messaging,
        secureStorage: storage);
    addTearDown(() async {
      controller.dispose();
      await messaging.close();
    });
    await Future<void>.delayed(Duration.zero);
    await controller.signIn(email: 'other@example.com', password: 'password');
    expect(log, isNot(contains('signIn:other@example.com')));
    messaging.deleteFails = false;
    await controller.signIn(email: 'other@example.com', password: 'password');
    expect(log, contains('signIn:other@example.com'));
  });

  test(
      'logout remains signed in when token cleanup and marker persistence fail, then retries',
      () async {
    final harness = _Harness();
    addTearDown(harness.dispose);
    await harness.settle();
    await harness.signIn();
    harness.storage.failMarkerWrite = true;
    harness.messaging.getFails = true;
    harness.messaging.deleteFails = true;
    await harness.controller.signOut();
    expect(harness.controller.state.status, AuthStatus.authenticated);
    expect(harness.controller.state.isLoading, isFalse);
    expect(harness.controller.state.errorMessage, authLogoutCleanupError);
    expect(harness.log, isNot(contains('logout:session-1')));
    expect(harness.log, isNot(contains('signOut')));
    await harness.signIn(email: 'other@example.com');
    expect(harness.log, isNot(contains('signIn:other@example.com')));
    harness.messaging.deleteFails = false;
    await harness.controller.signOut();
    expect(harness.log, contains('logout:session-1'));
    expect(harness.log, contains('signOut'));
    expect(harness.controller.state.status, AuthStatus.unauthenticated);
  });

  test(
      'logout remains signed in after unregister, delete and marker write fail across restart',
      () async {
    final harness = _Harness();
    await harness.settle();
    await harness.signIn();
    harness.storage.failMarkerWrite = true;
    harness.api.unregisterError = _backendError(statusCode: 500);
    harness.messaging.deleteFails = true;
    await harness.controller.signOut();
    expect(harness.controller.state.status, AuthStatus.authenticated);
    expect(harness.controller.state.errorMessage, authLogoutCleanupError);
    harness.controller.dispose();
    final restarted = AuthController(
        apiClient: harness.api,
        firebaseAuth: harness.auth,
        firebaseMessaging: harness.messaging,
        secureStorage: harness.storage);
    addTearDown(() async {
      restarted.dispose();
      await harness.messaging.close();
    });
    await harness.settle();
    expect(restarted.state.status, AuthStatus.authenticated);
    await restarted.signIn(email: 'other@example.com', password: 'password');
    expect(harness.log, isNot(contains('signIn:other@example.com')));
    harness.messaging.deleteFails = false;
    await restarted.signOut();
    expect(restarted.state.status, AuthStatus.unauthenticated);
  });

  test('successful server detachment permits sign-in when token deletion fails',
      () async {
    final harness = _Harness();
    addTearDown(harness.dispose);
    await harness.settle();
    await harness.signIn();
    harness.messaging.deleteFails = true;
    await harness.controller.signOut();
    await harness.signIn(email: 'other@example.com');
    expect(harness.log, contains('signIn:other@example.com'));
  });

  test('successful local deletion permits sign-in when server detachment fails',
      () async {
    final harness = _Harness();
    addTearDown(harness.dispose);
    await harness.settle();
    await harness.signIn();
    harness.api.unregisterError = _backendError(statusCode: 500);
    await harness.controller.signOut();
    harness.messaging.deleteFails = true;
    await harness.signIn(email: 'other@example.com');
    expect(harness.log, contains('signIn:other@example.com'));
  });

  test(
      'confirmed account closure clears the matching session despite FCM and storage failures',
      () async {
    final harness = _Harness();
    addTearDown(harness.dispose);
    await harness.settle();
    await harness.signIn();
    harness.storage.failMarkerWrite = true;
    harness.messaging.getFails = true;
    harness.messaging.deleteFails = true;
    await harness.controller.clearClosedAccountSession('session-1');
    expect(harness.controller.state.status, AuthStatus.unauthenticated);
    expect(harness.log, contains('signOut'));
  });

  test('confirmed closure cannot clear a different signed-in session',
      () async {
    final harness = _Harness();
    addTearDown(harness.dispose);
    await harness.settle();
    await harness.signIn();
    await harness.controller.clearClosedAccountSession('old-session');
    expect(harness.controller.state.status, AuthStatus.authenticated);
    expect(harness.log, isNot(contains('signOut')));
  });

  test('logout backend failure still clears the local session', () async {
    final harness = _Harness(fcmToken: 'fcm-token-logout');
    addTearDown(harness.dispose);
    await harness.settle();
    await harness.signIn();
    harness.api.unregisterError = _backendError(statusCode: 500);

    await harness.controller.signOut();

    expect(harness.controller.state.status, AuthStatus.unauthenticated);
    expect(harness.controller.state.sessionId, isNull);
    expect(harness.log, contains('signOut'));
    expect(harness.storage.values, isNot(contains('halaqaty_session_id')));
  });

  test(
    'account switch re-registers the device under the new identity token',
    () async {
      final harness = _Harness(fcmToken: 'fcm-token-shared');
      addTearDown(harness.dispose);
      await harness.settle();
      await harness.signIn(email: 'first@example.com');

      expect(harness.api.registrations.single.firebaseIdToken, 'id-token-1');
      expect(harness.api.registrations.single.token, 'fcm-token-shared');

      await harness.controller.signOut();
      harness.api.registrations.clear();

      harness.user.idToken = 'id-token-2';
      await harness.signIn(email: 'second@example.com');

      expect(harness.api.registrations, hasLength(1));
      final registration = harness.api.registrations.single;
      expect(registration.firebaseIdToken, 'id-token-2');
      expect(registration.token, 'fcm-token-shared');
      expect(harness.controller.state.sessionId, 'session-2');
      expect(harness.storage.values['halaqaty_session_id'], 'session-2');
    },
  );
  test('restoration keeps the session during a transient backend failure',
      () async {
    final log = <String>[];
    final storage = _FakeSecureStorage(log)
      ..values['halaqaty_session_id'] = 'old-session';
    final messaging = _FakeFirebaseMessaging(log, token: 'old-token');
    final api = _FakeAuthApiClient(log)
      ..getMeError = DioException(
          requestOptions: RequestOptions(path: '/auth/me'),
          type: DioExceptionType.connectionError);
    final controller = AuthController(
        apiClient: api,
        firebaseAuth: _FakeFirebaseAuth(log, _FakeUser(log, idToken: 'id')),
        firebaseMessaging: messaging,
        secureStorage: storage);
    addTearDown(() async {
      controller.dispose();
      await messaging.close();
    });
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(controller.state.status, AuthStatus.authenticated);
    expect(controller.state.sessionId, 'old-session');
  });

  test('a sign-in without internet says so, then works', () async {
    final harness = _Harness();
    addTearDown(harness.dispose);
    await harness.settle();
    await harness.signIn();
    // Signed out offline: the old token still has to go.
    harness.messaging
      ..getFails = true
      ..deleteError = FirebaseException(
          plugin: 'firebase_messaging',
          message: 'java.io.IOException: SERVICE_NOT_AVAILABLE');
    await harness.controller.logout();
    expect(harness.controller.state.status, AuthStatus.unauthenticated);

    await harness.signIn(email: 'second@example.com');
    expect(harness.controller.state.errorMessage, 'offline');
    expect(harness.controller.state.isLoading, isFalse);
    expect(harness.log, isNot(contains('signIn:second@example.com')));

    harness.messaging
      ..getFails = false
      ..deleteError = null;
    await harness.signIn(email: 'second@example.com');
    expect(harness.controller.state.isAuthenticated, isTrue);
  });

  // Without a code, Firebase had already forgotten the person by itself.
  for (final code in [
    'user-token-expired',
    'user-disabled',
    'user-not-found',
    'invalid-user-token',
    null,
  ]) {
    test('a start whose Firebase sign-in has ended ($code) signs out cleanly',
        () async {
      final log = <String>[];
      final storage = _FakeSecureStorage(log)
        ..values['halaqaty_session_id'] = 'old-session'
        ..values['halaqaty_session_owner'] = 'user-1';
      final messaging = _FakeFirebaseMessaging(log, token: 'old-token');
      final user = _FakeUser(log, idToken: 'id')
        ..idTokenError = FirebaseAuthException(code: code ?? 'unused');
      final controller = AuthController(
          apiClient: _FakeAuthApiClient(log),
          firebaseAuth: _FakeFirebaseAuth(log, code == null ? null : user),
          firebaseMessaging: messaging,
          secureStorage: storage);
      final statuses = <AuthStatus>[];
      controller.addListener((state) => statuses.add(state.status));
      addTearDown(() async {
        controller.dispose();
        await messaging.close();
      });
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(statuses, isNot(contains(AuthStatus.authenticated)));
      expect(controller.state.status, AuthStatus.unauthenticated);
      expect(controller.state.errorMessage, sessionMissingErrorKey);
      expect(log, containsAll(['deleteToken', 'signOut']));
      expect(storage.values, isEmpty);
    });
  }

  for (final code in ['network-request-failed', 'too-many-requests']) {
    test('a start that cannot renew the token ($code) keeps the session',
        () async {
      final log = <String>[];
      final storage = _FakeSecureStorage(log)
        ..values['halaqaty_session_id'] = 'old-session';
      final messaging = _FakeFirebaseMessaging(log, token: 'old-token');
      final user = _FakeUser(log, idToken: 'id')
        ..idTokenError = FirebaseAuthException(code: code);
      final controller = AuthController(
          apiClient: _FakeAuthApiClient(log),
          firebaseAuth: _FakeFirebaseAuth(log, user),
          firebaseMessaging: messaging,
          secureStorage: storage);
      final statuses = <AuthStatus>[];
      controller.addListener((state) => statuses.add(state.status));
      addTearDown(() async {
        controller.dispose();
        await messaging.close();
      });
      await Future<void>.delayed(const Duration(milliseconds: 30));

      // Signed out, even for a moment, would forget the person's language.
      expect(statuses, isNot(contains(AuthStatus.unauthenticated)));
      expect(controller.state.status, AuthStatus.authenticated);
      expect(controller.state.sessionId, 'old-session');
      expect(controller.state.errorMessage, isNull);
    });
  }

  group('a Firebase sign-in that ends while the app is open', () {
    Future<_Harness> signedIn() async {
      final h = _Harness();
      addTearDown(h.dispose);
      await h.settle();
      await h.signIn();
      h.log.clear();
      return h;
    }

    Future<void> wait() =>
        Future<void>.delayed(const Duration(milliseconds: 30));

    void expectEnded(_Harness h) {
      expect(h.controller.state.status, AuthStatus.unauthenticated);
      expect(h.controller.state.sessionId, isNull);
      expect(h.controller.state.errorMessage, sessionMissingErrorKey);
    }

    test('signs out once, secures the device and says why', () async {
      final h = await signedIn();
      h.auth.endSignIn();
      await wait();

      expectEnded(h);
      expect(h.log.where((entry) => entry == 'deleteToken'), hasLength(1));
      expect(h.log.where((entry) => entry == 'signOut'), hasLength(1));
      expect(h.storage.values, isEmpty);
    });

    test('leaves the signed-in screens before the device is secured', () async {
      final h = await signedIn();
      h.messaging.deleteTokenBarrier = Completer<void>();
      h.auth.endSignIn();
      await wait();
      expect(h.controller.state.status, AuthStatus.unknown);

      h.messaging.deleteTokenBarrier!.complete();
      await wait();
      expectEnded(h);
    });

    test('a change that is not an end, or a failing stream, does nothing',
        () async {
      final h = await signedIn();
      h.auth._changes.add(h.user);
      h.auth.failStream();
      await wait();

      expect(h.controller.state.status, AuthStatus.authenticated);
      expect(h.log, isEmpty);
    });

    test('a chosen sign-out is not repeated and gives no reason', () async {
      final h = await signedIn();
      await h.controller.signOut();
      await wait();

      expect(h.controller.state.status, AuthStatus.unauthenticated);
      expect(h.controller.state.errorMessage, isNull);
      expect(h.log.where((entry) => entry == 'deleteToken'), hasLength(1));
    });

    test('an account switch keeps the next person signed in', () async {
      final h = await signedIn();
      final leaving = h.controller.signOut();
      final arriving = h.signIn(email: 'next@example.com');
      await Future.wait([leaving, arriving]);
      await wait();

      expect(h.controller.state.status, AuthStatus.authenticated);
      expect(h.controller.state.sessionId, 'session-2');
      expect(h.controller.state.errorMessage, isNull);
    });

    test('a closed account is not signed out again and gives no reason',
        () async {
      final h = await signedIn();
      await h.controller.clearClosedAccountSession('session-1');
      await wait();

      expect(h.controller.state.errorMessage, isNull);
      expect(h.log, isNot(contains('deleteToken')));
    });

    test('a restored account that waits for Continue is signed out', () async {
      final h = _Harness();
      addTearDown(h.dispose);
      await h.settle();
      h.api.createSessionError = _pendingDeletion(DateTime.utc(2027, 1, 19));
      await h.signIn();
      h.auth._changes.add(h.user);
      await h.controller.restoreAccount();
      await wait();
      expect(h.controller.state.accountReturn?.restored, isTrue);

      h.auth.endSignIn();
      await wait();
      expectEnded(h);
      expect(h.controller.state.accountReturn, isNull);
      await h.controller.finishAccountReturn();
      expectEnded(h);
    });

    test('an end during sign-in is handled after it', () async {
      final h = _Harness();
      addTearDown(h.dispose);
      await h.settle();
      h.api.registrationBarrier = Completer<void>();
      final signingIn = h.signIn();
      await wait();
      h.auth.endSignIn();
      h.api.registrationBarrier!.complete();
      await signingIn;
      await wait();
      expectEnded(h);
    });

    test('a refused request says why, and the next sign-in clears it',
        () async {
      final h = await signedIn();
      await h.controller.logout();
      await wait();
      expectEnded(h);

      // A late refusal of another request changes nothing.
      await h.controller.logout();
      expectEnded(h);

      await h.signIn();
      expect(h.controller.state.errorMessage, isNull);
      await h.controller.signOut();
      expect(h.controller.state.errorMessage, isNull);
    });

    for (final isChosen in [true, false]) {
      test(
          'a retry after a failed cleanup '
          '${isChosen ? 'gives no reason' : 'still says why'}', () async {
        final h = await signedIn();
        h.storage.failCleanupWrite = true;
        if (isChosen) {
          await h.controller.signOut();
        } else {
          h.auth.endSignIn();
        }
        await wait();
        // Still signed in, so that the person can try again.
        expect(h.controller.state.status, AuthStatus.authenticated);
        expect(h.controller.state.errorMessage, authLocalCleanupError);
        expect(h.log.where((entry) => entry == 'deleteToken'), hasLength(1));

        h.storage.failCleanupWrite = false;
        await h.controller.logout();
        expect(h.controller.state.status, AuthStatus.unauthenticated);
        expect(h.controller.state.errorMessage,
            isChosen ? isNull : sessionMissingErrorKey);
      });
    }

    test('an end after a failed chosen sign-out still signs out', () async {
      final h = await signedIn();
      h.storage.failCleanupWrite = true;
      await h.controller.signOut();
      expect(h.controller.state.status, AuthStatus.authenticated);

      h.storage.failCleanupWrite = false;
      // The plugin forgets the person whenever Firebase does.
      h.auth.endSignIn();
      await wait();
      expectEnded(h);
    });

    testWidgets('a push service that never answers does not hold the person',
        (tester) async {
      final h = _Harness();
      addTearDown(h.dispose);
      await tester.pump();
      await h.signIn();
      h.messaging.deleteTokenBarrier = Completer<void>();
      h.auth.endSignIn();
      await tester.pump(const Duration(seconds: 1));
      expect(h.controller.state.status, AuthStatus.unknown);

      await tester.pump(const Duration(seconds: 10));
      await tester.pump();
      expectEnded(h);
      // The next sign-in deletes the old push token first.
      expect(h.storage.values, contains('halaqaty_fcm_cleanup_pending'));
    });

    testWidgets('a push token deleted late is registered for the next person',
        (tester) async {
      final h = _Harness();
      addTearDown(h.dispose);
      await tester.pump();
      await h.signIn();
      final late = h.messaging.deleteTokenBarrier = Completer<void>();
      unawaited(h.controller.signOut());
      await tester.pump(const Duration(seconds: 11));
      expect(h.controller.state.status, AuthStatus.unauthenticated);

      h.messaging.deleteTokenBarrier = null;
      await h.signIn(email: 'next@example.com');
      final before = h.api.registrations.length;
      late.complete();
      await tester.pump();
      await tester.pump();
      expect(h.api.registrations, hasLength(before + 1));
    });

    testWidgets('a sign-in says so when the push service never answers',
        (tester) async {
      final h = _Harness();
      addTearDown(h.dispose);
      await tester.pump();
      h.storage.values['halaqaty_fcm_cleanup_pending'] = '1';
      h.messaging.deleteTokenBarrier = Completer<void>();
      unawaited(h.signIn());
      await tester.pump(const Duration(seconds: 11));
      await tester.pump();
      expect(h.controller.state.isLoading, isFalse);
      expect(h.controller.state.errorMessage, authFcmCleanupError);
    });

    testWidgets('a stuck registration of the push token does not hold an end',
        (tester) async {
      final h = _Harness();
      addTearDown(h.dispose);
      await tester.pump();
      h.messaging.getTokenBarrier = Completer<void>();
      unawaited(h.signIn());
      await tester.pump();
      h.auth.endSignIn();
      await tester.pump(const Duration(seconds: 11));
      await tester.pump();
      expectEnded(h);
    });

    test('the reason can be forgotten after an account closure', () async {
      final h = await signedIn();
      h.auth.endSignIn();
      await wait();
      h.controller.forgetEndedSignIn();
      expect(h.controller.state.errorMessage, isNull);
    });
  });

  group('reading the account after an offline start', () {
    final offline = DioException(
        requestOptions: RequestOptions(path: '/auth/me'),
        type: DioExceptionType.connectionError);

    Future<_Harness> startOffline() async {
      final harness = _Harness(restoresSession: true)..api.getMeError = offline;
      addTearDown(harness.dispose);
      await pumpEventQueue();
      expect(harness.controller.state.isAuthenticated, isTrue);
      expect(harness.controller.state.user, isNull);
      harness.log.clear();
      harness.api.registrations.clear();
      return harness;
    }

    test('ends in the state of an online start', () async {
      final harness = await startOffline();
      harness.api.getMeError = null;
      await harness.controller.loadMissingUser(canApply: () => true);

      final online = _Harness(restoresSession: true);
      addTearDown(online.dispose);
      await pumpEventQueue();

      final late = harness.controller.state;
      final normal = online.controller.state;
      expect(late.user!.id, normal.user!.id);
      expect(late.sessionId, normal.sessionId);
      expect(late.status, normal.status);
      expect(late.needsProfileCompletion, normal.needsProfileCompletion);
      expect(late.needsTermsAcceptance, normal.needsTermsAcceptance);
      expect(late.errorMessage, isNull);
      expect(late.isLoading, isFalse);
      expect(harness.storage.values, online.storage.values);
      expect(harness.api.registrations, hasLength(1));
    });

    test('still offline, the person stays signed in without an error',
        () async {
      final harness = await startOffline();
      final before = harness.controller.state;

      await harness.controller.loadMissingUser(canApply: () => true);
      harness.user.idTokenError =
          FirebaseAuthException(code: 'network-request-failed');
      await harness.controller.loadMissingUser(canApply: () => true);

      expect(harness.controller.state, same(before));
    });

    // The server answers 401 for a revoked session, and for an account that
    // is closed, closed by staff or waiting for deletion.
    test('a refused session signs out', () async {
      final harness = await startOffline();
      harness.api.getMeError = _backendError();

      await harness.controller.loadMissingUser(canApply: () => true);

      expect(harness.controller.state.status, AuthStatus.unauthenticated);
      expect(harness.controller.state.errorMessage, sessionMissingErrorKey);
      expect(harness.storage.values, isEmpty);
    });

    for (final (code, isSignedIn) in [
      ('user-disabled', false),
      ('user-token-expired', false),
      ('user-not-found', false),
      ('invalid-user-token', false),
      ('too-many-requests', true),
    ]) {
      test('Firebase answering $code ${isSignedIn ? 'waits' : 'signs out'}',
          () async {
        final harness = await startOffline();
        harness.user.idTokenError = FirebaseAuthException(code: code);

        await harness.controller.loadMissingUser(canApply: () => true);

        expect(harness.controller.state.isAuthenticated, isSignedIn);
        expect(harness.controller.state.errorMessage,
            isSignedIn ? isNull : sessionMissingErrorKey);
      });
    }

    for (final (answer, error) in [
      ('an account', null),
      ('a refusal', _backendError()),
    ]) {
      test('a late reply with $answer never touches the next person', () async {
        final harness = await startOffline();
        final reply = harness.api.getMeBarrier = Completer<void>();
        harness.api.getMeError = error;
        final loading =
            harness.controller.loadMissingUser(canApply: () => true);
        await pumpEventQueue();
        // Signing out does not wait for the reply.
        await harness.controller.signOut();
        await harness.signIn(email: 'next@example.com');
        final next = harness.controller.state;
        final stored = {...harness.storage.values};
        expect(next.user!.id, 'user-1');

        reply.complete();
        await loading;

        expect(harness.controller.state, same(next));
        expect(harness.storage.values, stored);
      });
    }

    test('a late reply after signing out stores nothing', () async {
      final harness = await startOffline();
      final reply = harness.api.getMeBarrier = Completer<void>();
      harness.api.getMeError = null;
      final loading = harness.controller.loadMissingUser(canApply: () => true);
      await pumpEventQueue();
      await harness.controller.signOut();
      reply.complete();
      await loading;

      expect(harness.controller.state.status, AuthStatus.unauthenticated);
      expect(harness.controller.state.user, isNull);
      expect(harness.storage.values, isEmpty);
    });

    test('calls during one read send no second one', () async {
      final harness = await startOffline();
      final reply = harness.api.getMeBarrier = Completer<void>();
      harness.api.getMeError = null;
      final loads = [
        for (var call = 0; call < 3; call++)
          harness.controller.loadMissingUser(canApply: () => true)
      ];
      await pumpEventQueue();
      reply.complete();
      await Future.wait(loads);
      await harness.controller.loadMissingUser(canApply: () => true);

      expect(harness.log.where((entry) => entry.startsWith('getMe')),
          hasLength(1));
    });

    test('a room that opens while the owner is stored keeps the user out',
        () async {
      final harness = await startOffline();
      harness.api.getMeError = null;
      final write = harness.storage.ownerWriteBarrier = Completer<void>();
      var isRoomOpen = false;
      final loading =
          harness.controller.loadMissingUser(canApply: () => !isRoomOpen);
      await pumpEventQueue();
      isRoomOpen = true;
      write.complete();
      await loading;

      expect(harness.controller.state.user, isNull);
      // The owner belongs to the open session, so signing out still clears
      // this person's drafts and leaves nothing behind.
      expect(harness.storage.values['halaqaty_session_owner'], 'restored-user');
      final drafts =
          PendingMessageStore(harness.storage, userId: 'restored-user');
      await drafts.save(const PendingMessageEnvelope(
          circleId: 'circle-1', idempotencyKey: 'key-1', content: 'draft'));
      await harness.controller.signOut();
      expect(harness.storage.values, isEmpty);
    });

    test('a reply at a bad moment is dropped, and a later call reads again',
        () async {
      final harness = await startOffline();
      harness.api.getMeError = null;

      await harness.controller.loadMissingUser(canApply: () => false);
      expect(harness.controller.state.user, isNull);

      await harness.controller.loadMissingUser(canApply: () => true);
      expect(harness.controller.state.user, isNotNull);
    });
  });

  test('failed cleanup tombstone write blocks local logout until retry',
      () async {
    final harness = _Harness();
    addTearDown(harness.dispose);
    await harness.settle();
    await harness.signIn();
    harness.storage.failCleanupWrite = true;
    await harness.controller.signOut();
    expect(harness.controller.state.status, AuthStatus.authenticated);
    expect(harness.controller.state.errorMessage, authLocalCleanupError);
    expect(harness.storage.values, contains('halaqaty_session_id'));
    expect(harness.log, isNot(contains('signOut')));
    harness.storage.failCleanupWrite = false;
    await harness.controller.signOut();
    expect(harness.controller.state.status, AuthStatus.unauthenticated);
  });

  test('unreadable cleanup tombstone cannot be overwritten by retry', () async {
    final log = <String>[];
    final storage = _FakeSecureStorage(log)
      ..values['halaqaty_local_cleanup_pending'] = 'user:old-user'
      ..failCleanupRead = true;
    final messaging = _FakeFirebaseMessaging(log);
    final controller = AuthController(
        apiClient: _FakeAuthApiClient(log),
        firebaseAuth: _FakeFirebaseAuth(log, null),
        firebaseMessaging: messaging,
        secureStorage: storage);
    addTearDown(() async {
      controller.dispose();
      await messaging.close();
    });
    await Future<void>.delayed(Duration.zero);
    await controller.signOut();
    expect(storage.values['halaqaty_local_cleanup_pending'], 'user:old-user');
    expect(controller.state.errorMessage, authLocalCleanupError);
  });
}
