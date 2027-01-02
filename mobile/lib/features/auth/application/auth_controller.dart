import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/error_text.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../chat/data/pending_message_store.dart';
import '../data/auth_api_client.dart';

const _sessionIdKey = 'halaqaty_session_id';
const _sessionOwnerKey = 'halaqaty_session_owner';
const _fcmCleanupPendingKey = 'halaqaty_fcm_cleanup_pending';
const _localCleanupPendingKey = 'halaqaty_local_cleanup_pending';
const authAlreadySignedInError = 'Sign out before using another account.';
const authLocalCleanupError =
    'Could not finish signing out on this device. Please try again.';
const authLogoutCleanupError = 'Could not sign out safely. Please try again.';
const authFcmCleanupError =
    'Unable to safely clear the previous device notification token. Please try again.';

/// How long signing in or out waits for each Firebase answer that it can go on
/// without.
const _firebaseWait = Duration(seconds: 10);

/// Firebase's answers for a sign-in that is no longer valid.
const _endedFirebaseSignIn = {
  'user-disabled',
  'user-not-found',
  'user-token-expired',
  'invalid-user-token',
};

enum AuthStatus { unknown, authenticated, unauthenticated }

/// Why a restore, or a deletion of a closed account, did not finish.
enum AccountReturnProblem { refused, tryAgain, offline }

/// A sign-in that reached an account waiting for erasure. Firebase stays
/// signed in until the person restores the account or signs out.
class AccountReturn {
  const AccountReturn({
    required this.eraseAfter,
    this.isRestoring = false,
    this.restored = false,
    this.problem,
  });

  final DateTime eraseAfter;
  final bool isRestoring;

  /// The account is open and its session stored; the success message stays
  /// until the person continues.
  final bool restored;
  final AccountReturnProblem? problem;
}

/// A sign-in that reached an account closed by app staff (F-022). Firebase
/// stays signed in until the person signs out, so they can ask for deletion.
class StaffClosure {
  const StaffClosure({
    this.reason,
    this.explanation,
    this.closedAt,
    this.preferredLanguage,
    this.eraseAfter,
    this.isRequesting = false,
    this.problem,
  });

  /// Null when the server has no reason for the closure.
  final String? reason;
  final String? explanation;

  /// Null when only the email is remembered from an erased account.
  final DateTime? closedAt;

  /// The app language the person chose, when the server sent it.
  final String? preferredLanguage;

  /// No account is known: the email belonged to one that was erased.
  bool get isEmailOnly => closedAt == null;

  /// Set once the person asked for deletion.
  final DateTime? eraseAfter;
  final bool isRequesting;
  final AccountReturnProblem? problem;

  /// The same closure after a deletion request changed.
  StaffClosure withRequest({
    DateTime? eraseAfter,
    bool isRequesting = false,
    AccountReturnProblem? problem,
  }) =>
      StaffClosure(
        reason: reason,
        explanation: explanation,
        closedAt: closedAt,
        preferredLanguage: preferredLanguage,
        eraseAfter: eraseAfter ?? this.eraseAfter,
        isRequesting: isRequesting,
        problem: problem,
      );
}

class AuthState {
  const AuthState({
    this.status = AuthStatus.unknown,
    this.sessionId,
    this.user,
    this.errorMessage,
    this.isLoading = false,
    this.accountReturn,
    this.staffClosure,
  });

  final AuthStatus status;
  final String? sessionId;
  final BackendUser? user;
  final String? errorMessage;
  final bool isLoading;
  final AccountReturn? accountReturn;
  final StaffClosure? staffClosure;

  /// The sign-in worked, but the account does not open.
  bool get isHeldAtSignIn => accountReturn != null || staffClosure != null;

  bool get isAuthenticated => status == AuthStatus.authenticated;

  /// A signed-in person whose profile has no date of birth yet. An unknown
  /// user (the profile could not be read) is not held back here; the server
  /// still refuses every circle until the profile is complete (ADR-040).
  bool get needsProfileCompletion =>
      isAuthenticated && (user?.needsProfileCompletion ?? false);

  /// A signed-in person who has not accepted the current terms of use. Like
  /// the profile gate, an unknown user is not held back (OQ-078).
  bool get needsTermsAcceptance =>
      isAuthenticated && (user?.needsTermsAcceptance ?? false);

  AuthState copyWith({
    AuthStatus? status,
    String? sessionId,
    BackendUser? user,
    String? errorMessage,
    bool? isLoading,
    bool clearError = false,
    bool clearSession = false,
    AccountReturn? accountReturn,
    bool clearAccountReturn = false,
    StaffClosure? staffClosure,
  }) {
    return AuthState(
      status: status ?? this.status,
      sessionId: clearSession ? null : (sessionId ?? this.sessionId),
      user: clearSession ? null : (user ?? this.user),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      isLoading: isLoading ?? this.isLoading,
      accountReturn:
          clearAccountReturn ? null : (accountReturn ?? this.accountReturn),
      staffClosure: staffClosure ?? this.staffClosure,
    );
  }
}

/// What became of an attempt to accept the terms (OQ-078, FR-074).
enum TermsAcceptance {
  accepted,

  /// The server shows newer terms than this version of the app carries.
  outdatedApp,
  failed,
}

class AuthController extends StateNotifier<AuthState> {
  AuthController({
    required AuthApiClient apiClient,
    required FirebaseAuth firebaseAuth,
    required FirebaseMessaging firebaseMessaging,
    required FlutterSecureStorage secureStorage,
  })  : _apiClient = apiClient,
        _firebaseAuth = firebaseAuth,
        _firebaseMessaging = firebaseMessaging,
        _secureStorage = secureStorage,
        super(const AuthState()) {
    // FCM registration tokens remain the backend delivery target, not FIDs.
    // ignore: deprecated_member_use
    _tokenRefreshSubscription = _firebaseMessaging.onTokenRefresh.listen(
      (_) => unawaited(registerCurrentFcmToken()),
    );
    unawaited(_serializeAuth(_initialize));
    _signInSubscription = _firebaseAuth.authStateChanges().listen((user) {
      if (user == null) unawaited(_serializeAuth(_followFirebaseSignOut));
    }, onError: (Object _) {
      // Not an ended sign-in; a refused request still signs out.
    });
  }

  final AuthApiClient _apiClient;
  final FirebaseAuth _firebaseAuth;
  final FirebaseMessaging _firebaseMessaging;
  final FlutterSecureStorage _secureStorage;
  late final StreamSubscription<String> _tokenRefreshSubscription;
  late final StreamSubscription<User?> _signInSubscription;
  int _authGeneration = 0;
  Completer<void>? _localCleanup;
  bool _localCleanupPending = false;
  String? _cleanupUserId;
  Completer<void>? _tokenRemoval;
  final _tokenRegistrations = <Completer<void>>{};
  Future<void>? _logoutInFlight;
  String? _logoutSession;
  Future<void> _authTail = Future.value();
  bool _fcmCleanupPending = false;
  bool _restorationUncertain = false;
  bool _isLoadingMissingUser = false;

  /// The last session ended without the person choosing to sign out. They are
  /// told so until they sign in again.
  bool _hasSignInEnded = false;

  Future<void> _serializeAuth(Future<void> Function() action) {
    final operation = _authTail.then((_) => action());
    _authTail = operation.then((_) {}, onError: (Object _, StackTrace __) {});
    return operation;
  }

  Future<void> _init() async {
    final pending = await _secureStorage.read(key: _localCleanupPendingKey);
    if (pending != null) {
      _cleanupUserId =
          pending.startsWith('user:') ? pending.substring(5) : null;
      _localCleanupPending = true;
      await _clearLocalSession();
      return;
    }
    final storedSessionId = await _secureStorage.read(key: _sessionIdKey);
    final firebaseUser = _firebaseAuth.currentUser;
    if (storedSessionId != null) {
      _cleanupUserId = await _secureStorage.read(key: _sessionOwnerKey);
    }

    if (storedSessionId != null) {
      BackendUser? user;
      // Firebase forgets the person by itself once it learns that the sign-in
      // has ended. The session, drafts and push token are still here.
      var unauthorized = firebaseUser == null;
      try {
        if (!unauthorized) user = await _readUser(storedSessionId);
      } on DioException catch (error) {
        unauthorized = error.response?.statusCode == 401;
      } on FirebaseAuthException catch (error) {
        // The password was reset elsewhere, or the account was disabled or
        // deleted: this sign-in is over, like a 401. After any other failure,
        // such as being offline, the session stays.
        unauthorized = _isSignInEnded(error);
      }
      if (unauthorized) {
        state = state.copyWith(sessionId: storedSessionId);
        await _endSignIn();
        return;
      }
      if (user != null) await _storeOwner(user);
      state = state.copyWith(
        status: AuthStatus.authenticated,
        sessionId: storedSessionId,
        user: user,
      );
      await registerCurrentFcmToken();
      return;
    }
    if (firebaseUser != null) _restorationUncertain = true;
    state = state.copyWith(status: AuthStatus.unauthenticated);
  }

  /// Null when Firebase has no token to ask with.
  Future<BackendUser?> _readUser(String sessionId) async {
    final token = await _requireFirebaseIDToken();
    if (token == null || token.isEmpty) return null;
    return _apiClient.getMe(firebaseIdToken: token, sessionId: sessionId);
  }

  Future<void> _storeOwner(BackendUser user) async {
    _cleanupUserId = user.id;
    await _secureStorage.write(key: _sessionOwnerKey, value: user.id);
  }

  /// Reads the account when the start could not, and then continues as that
  /// start would have. A sign-in that has ended signs out; after any other
  /// failure the person stays signed in, without an error, until a later call.
  ///
  /// The answer is dropped when [canApply] says that this is a bad moment.
  Future<void> loadMissingUser({required bool Function() canApply}) async {
    final sessionId = state.sessionId;
    if (_isLoadingMissingUser || sessionId == null || !_lacksUser(sessionId)) {
      return;
    }
    _isLoadingMissingUser = true;
    try {
      // Read outside the queue, so that signing out never waits for it.
      final user = await _readUser(sessionId);
      if (user == null) return;
      await _serializeAuth(() async {
        if (!_lacksUser(sessionId)) return;
        await _storeOwner(user);
        // Asked after the write, with nothing left to wait for: a room may
        // have opened meanwhile. The stored owner stays right for the session.
        if (!_lacksUser(sessionId) || !canApply()) return;
        state = state.copyWith(user: user);
        await registerCurrentFcmToken();
      });
    } catch (error) {
      if (_isSignInEnded(error) && _lacksUser(sessionId)) await logout();
    } finally {
      _isLoadingMissingUser = false;
    }
  }

  /// Whether [sessionId] is still the open session, and its user is unknown.
  bool _lacksUser(String sessionId) =>
      mounted &&
      state.isAuthenticated &&
      state.sessionId == sessionId &&
      state.user == null;

  bool _isSignInEnded(Object error) => switch (error) {
        DioException(:final response) => response?.statusCode == 401,
        FirebaseAuthException(:final code) =>
          _endedFirebaseSignIn.contains(code),
        _ => false,
      };

  Future<void> _initialize() async {
    try {
      await _init();
    } catch (_) {
      _restorationUncertain = true;
      if (mounted) {
        state = const AuthState(
            status: AuthStatus.unauthenticated,
            errorMessage: authLocalCleanupError);
      }
    }
  }

  Future<void> register({
    required String email,
    required String password,
    required String displayName,
    required String preferredLanguage,
  }) =>
      _serializeAuth(() => _register(
            email: email,
            password: password,
            displayName: displayName,
            preferredLanguage: preferredLanguage,
          ));

  Future<void> _register({
    required String email,
    required String password,
    required String displayName,
    required String preferredLanguage,
  }) async {
    if (state.isAuthenticated) {
      state = state.copyWith(errorMessage: authAlreadySignedInError);
      return;
    }
    _authGeneration++;
    _hasSignInEnded = false;
    await _localCleanup?.future;
    await _tokenRemoval?.future;
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      if (!await _prepareFcmForNewSession()) return;
      await _firebaseAuth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );

      final token = await _requireFirebaseIDToken();
      if (token == null) {
        await _clearLocalSession();
        state = state.copyWith(
          errorMessage: sessionMissingErrorKey,
          isLoading: false,
        );
        return;
      }

      final session = await _apiClient.register(
        firebaseIdToken: token,
        request: RegisterRequest(
          displayName: displayName,
          preferredLanguage: preferredLanguage,
        ),
      );

      await _secureStorage.write(key: _sessionOwnerKey, value: session.user.id);
      await _secureStorage.write(key: _sessionIdKey, value: session.sessionId);
      state = state.copyWith(
        status: AuthStatus.authenticated,
        sessionId: session.sessionId,
        user: session.user,
        isLoading: false,
      );
      await registerCurrentFcmToken(token);
    } on FirebaseAuthException catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: e.code,
      );
    } on DioException catch (e) {
      final replaySession = _sessionFromConflictReplay(e);
      if (replaySession != null) {
        await _secureStorage.write(
            key: _sessionOwnerKey, value: replaySession.user.id);
        await _secureStorage.write(
          key: _sessionIdKey,
          value: replaySession.sessionId,
        );
        state = state.copyWith(
          status: AuthStatus.authenticated,
          sessionId: replaySession.sessionId,
          user: replaySession.user,
          isLoading: false,
        );
        await registerCurrentFcmToken();
        return;
      }
      if (_holdStaffClosure(e)) return;
      await _handleDioError(e);
    } catch (e) {
      state = state.copyWith(isLoading: false, errorMessage: unknownErrorKey);
    }
  }

  Future<void> signIn({required String email, required String password}) =>
      _serializeAuth(() => _signIn(email: email, password: password));

  Future<void> _signIn(
      {required String email, required String password}) async {
    if (state.isAuthenticated) {
      state = state.copyWith(errorMessage: authAlreadySignedInError);
      return;
    }
    _authGeneration++;
    _hasSignInEnded = false;
    await _localCleanup?.future;
    await _tokenRemoval?.future;
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      if (!await _prepareFcmForNewSession()) return;
      await _firebaseAuth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );

      final token = await _requireFirebaseIDToken();
      if (token == null) {
        await _clearLocalSession();
        state = state.copyWith(
          errorMessage: sessionMissingErrorKey,
          isLoading: false,
        );
        return;
      }

      final session = await _apiClient.createSession(firebaseIdToken: token);
      await _storeSession(session);

      state = state.copyWith(
        status: AuthStatus.authenticated,
        sessionId: session.sessionId,
        user: session.user,
        isLoading: false,
      );
      await registerCurrentFcmToken(token);
    } on FirebaseAuthException catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: e.code,
      );
    } on DioException catch (e) {
      final eraseAfter = _pendingDeletionDate(e);
      if (eraseAfter != null) {
        state = state.copyWith(
            isLoading: false,
            accountReturn: AccountReturn(eraseAfter: eraseAfter));
        return;
      }
      if (_holdStaffClosure(e)) return;
      await _handleDioError(e);
    } catch (e) {
      state = state.copyWith(isLoading: false, errorMessage: unknownErrorKey);
    }
  }

  /// Cancels the pending deletion of the account just signed in to.
  Future<void> restoreAccount() => _serializeAuth(_restoreAccount);

  Future<void> _restoreAccount() async {
    final waiting = state.accountReturn;
    if (waiting == null || waiting.restored || waiting.isRestoring) return;
    state = state.copyWith(
        accountReturn:
            AccountReturn(eraseAfter: waiting.eraseAfter, isRestoring: true));
    AccountReturnProblem? problem;
    try {
      final token = await _requireFirebaseIDToken();
      if (token == null) {
        problem = AccountReturnProblem.refused;
      } else {
        final session = await _apiClient.reactivate(firebaseIdToken: token);
        await _storeSession(session);
        if (!mounted) return;
        state = state.copyWith(
          sessionId: session.sessionId,
          user: session.user,
          accountReturn:
              AccountReturn(eraseAfter: waiting.eraseAfter, restored: true),
        );
        return;
      }
    } on DioException catch (e) {
      if (!mounted || _holdStaffClosure(e)) return;
      problem = _returnProblem(e);
    } catch (_) {
      problem = AccountReturnProblem.tryAgain;
    }
    if (!mounted) return;
    state = state.copyWith(
        accountReturn:
            AccountReturn(eraseAfter: waiting.eraseAfter, problem: problem));
  }

  /// Opens the app after the person read that the account is back.
  Future<void> finishAccountReturn() => _serializeAuth(() async {
        if (state.accountReturn?.restored != true) return;
        state = state.copyWith(
            status: AuthStatus.authenticated, clearAccountReturn: true);
        await registerCurrentFcmToken();
      });

  /// Signs out instead of restoring the account, or from a closed one.
  Future<void> leaveAccountReturn() => _serializeAuth(() async {
        if (!state.isHeldAtSignIn) return;
        await _clearLocalSession();
      });

  AccountReturnProblem _returnProblem(DioException e) =>
      switch (e.response?.statusCode) {
        401 || 409 => AccountReturnProblem.refused,
        null when e.type == DioExceptionType.connectionError =>
          AccountReturnProblem.offline,
        _ => AccountReturnProblem.tryAgain,
      };

  /// Asks for the data of an account closed by app staff to be deleted. The
  /// account stays closed.
  Future<void> requestClosedAccountDeletion() =>
      _serializeAuth(_requestClosedAccountDeletion);

  Future<void> _requestClosedAccountDeletion() async {
    final closure = state.staffClosure;
    if (closure == null || closure.eraseAfter != null) return;
    state =
        state.copyWith(staffClosure: closure.withRequest(isRequesting: true));
    DateTime? eraseAfter;
    AccountReturnProblem? problem;
    try {
      final token = await _requireFirebaseIDToken();
      if (token == null) {
        problem = AccountReturnProblem.refused;
      } else {
        eraseAfter =
            await _apiClient.deleteClosedAccount(firebaseIdToken: token);
      }
    } on DioException catch (e) {
      problem = _returnProblem(e);
    } catch (_) {
      problem = AccountReturnProblem.tryAgain;
    }
    if (!mounted) return;
    state = state.copyWith(
        staffClosure:
            closure.withRequest(eraseAfter: eraseAfter, problem: problem));
  }

  /// Shows the closure when app staff closed the account that [e] is about.
  /// Returns false for any other refusal.
  bool _holdStaffClosure(DioException e) {
    final data = e.response?.data;
    if (e.response?.statusCode != 403 || data is! Map<String, dynamic>) {
      return false;
    }
    final error = data['error'];
    if (error is! Map<String, dynamic> ||
        error['code'] != 'ERR_ACCOUNT_CLOSED_BY_STAFF') {
      return false;
    }
    DateTime? date(String key) => DateTime.tryParse(data[key] as String? ?? '');
    state = state.copyWith(
      isLoading: false,
      clearAccountReturn: true,
      staffClosure: StaffClosure(
        reason: data['reason'] as String?,
        explanation: data['explanation'] as String?,
        closedAt: date('closed_at'),
        preferredLanguage: data['preferred_language'] as String?,
        eraseAfter: date('erase_after'),
      ),
    );
    return true;
  }

  Future<void> _storeSession(BackendSessionResponse session) async {
    await _secureStorage.write(key: _sessionOwnerKey, value: session.user.id);
    await _secureStorage.write(key: _sessionIdKey, value: session.sessionId);
  }

  DateTime? _pendingDeletionDate(DioException e) {
    final data = e.response?.data;
    if (e.response?.statusCode != 403 || data is! Map<String, dynamic>) {
      return null;
    }
    final error = data['error'];
    if (error is! Map<String, dynamic> ||
        error['code'] != 'ERR_ACCOUNT_PENDING_DELETION') {
      return null;
    }
    final eraseAfter = data['erase_after'];
    return eraseAfter is String ? DateTime.tryParse(eraseAfter) : null;
  }

  /// Signs out because the person chose to.
  Future<void> signOut() => _leave(_performLogout);

  /// Signs out because the session is over, and tells the person. Also tries a
  /// failed sign-out again.
  Future<void> logout() => _leave(() =>
      // Trying again keeps what the first attempt knew about the reason.
      _isSignOutUnfinished ? _performLogout() : _endSignIn());

  Future<void> _leave(Future<void> Function() action) {
    final sessionId = state.sessionId;
    final pending = _logoutInFlight;
    if (pending != null) {
      if (_logoutSession == sessionId) return pending;
      return pending.then((_) {
        if (mounted && state.sessionId == sessionId) return _leave(action);
      });
    }
    _logoutSession = sessionId;
    final operation = _serializeAuth(() async {
      if (mounted && state.sessionId == sessionId) await action();
    }).whenComplete(() {
      _logoutInFlight = null;
      _logoutSession = null;
    });
    _logoutInFlight = operation;
    return operation;
  }

  /// Firebase forgot the person: the password was reset elsewhere, or the
  /// account was disabled or deleted. Being offline never causes this. Asked
  /// when the queue gets here, so a chosen sign-out has left no session, and
  /// after an account switch the next person is signed in.
  Future<void> _followFirebaseSignOut() async {
    if (!mounted ||
        state.sessionId == null ||
        _firebaseAuth.currentUser != null ||
        _hasSignInEnded) {
      return;
    }
    await _endSignIn();
  }

  /// The person can try a sign-out again that could not secure the device.
  bool get _isSignOutUnfinished =>
      state.errorMessage == authLogoutCleanupError ||
      state.errorMessage == authLocalCleanupError;

  Future<void> _endSignIn() async {
    final sessionId = state.sessionId;
    if (sessionId == null) return _performLogout();
    _hasSignInEnded = true;
    // Not shown as signed in meanwhile: a live room closes at once, and the app
    // opens no notification for a person who is leaving.
    state =
        state.copyWith(status: AuthStatus.unknown, clearAccountReturn: true);
    await _performLogout();
    // Still here only when the device could not be secured: signing out can
    // then be tried again.
    if (mounted && state.sessionId == sessionId) {
      state = state.copyWith(status: AuthStatus.authenticated);
    }
  }

  /// Another screen already told the person why they are signed out.
  void forgetEndedSignIn() {
    _hasSignInEnded = false;
    if (state.errorMessage == sessionMissingErrorKey) {
      state = state.copyWith(clearError: true);
    }
  }

  /// Clears a matching session after confirmed account closure removed its tokens.
  Future<void> clearClosedAccountSession(String sessionId) =>
      _serializeAuth(() async {
        if (!mounted || state.sessionId != sessionId) return;
        await _clearFcmCleanupPending();
        if (!mounted || state.sessionId != sessionId) return;
        await _clearLocalSession();
      });

  Future<void> _performLogout() async {
    final currentSessionID = state.sessionId;
    final generation = _authGeneration;
    state = state.copyWith(isLoading: true, clearError: true);
    final removal = Completer<void>();
    _tokenRemoval = removal;
    void releaseRemoval() {
      if (!removal.isCompleted) {
        _tokenRemoval = null;
        removal.complete();
      }
    }

    var allowLocalCleanup = currentSessionID == null;
    try {
      await Future.wait(_tokenRegistrations.map((entry) => entry.future));
      if (!mounted ||
          state.sessionId != currentSessionID ||
          _authGeneration != generation) {
        return;
      }
      if (currentSessionID == null) return;
      final markerPersisted = await _markFcmCleanupPending();
      String? token;
      try {
        token = await _requireFirebaseIDToken().timeout(_firebaseWait);
      } catch (_) {
        // Local token deletion can still secure the device.
      }
      if (!mounted ||
          state.sessionId != currentSessionID ||
          _authGeneration != generation) {
        return;
      }
      var detached = false;
      if (token != null && token.isNotEmpty) {
        try {
          final fcmToken =
              // ignore: deprecated_member_use
              await _firebaseMessaging.getToken().timeout(_firebaseWait);
          if (!mounted ||
              state.sessionId != currentSessionID ||
              _authGeneration != generation) {
            return;
          }
          if (fcmToken != null && fcmToken.isNotEmpty) {
            await _apiClient.unregisterFcmToken(
                firebaseIdToken: token,
                sessionId: currentSessionID,
                token: fcmToken);
            detached = true;
          }
        } catch (_) {
          // Local token deletion can still secure the device.
        }
      }
      if (!mounted ||
          state.sessionId != currentSessionID ||
          _authGeneration != generation) {
        return;
      }
      try {
        await _deletePushToken();
        detached = true;
      } catch (_) {
        // The persisted marker protects the next sign-in if deletion fails.
      }
      if (!mounted ||
          state.sessionId != currentSessionID ||
          _authGeneration != generation) {
        return;
      }
      if (detached) await _clearFcmCleanupPending();
      if (!detached && !markerPersisted) {
        state = state.copyWith(
            isLoading: false, errorMessage: authLogoutCleanupError);
        return;
      }
      allowLocalCleanup = true;
      releaseRemoval();
      if (token != null && token.isNotEmpty) {
        await _apiClient.logout(
            firebaseIdToken: token, sessionId: currentSessionID);
      }
    } on DioException {
      // Best-effort backend logout after device cleanup is safe.
    } finally {
      releaseRemoval();
      if (allowLocalCleanup &&
          mounted &&
          state.sessionId == currentSessionID &&
          _authGeneration == generation) {
        await _clearLocalSession();
      }
    }
  }

  /// Keep timezone-dependent planning and calendar providers in sync after a
  /// successful profile save, without waiting for the next auth refresh.
  /// Takes the timezone and date-of-birth year of a saved profile, so the
  /// calendar and the profile-completion gate follow it at once.
  void applySavedProfile({required String timezone, int? birthYear}) {
    final user = state.user;
    if (user == null) return;
    state = state.copyWith(
      user: BackendUser(
        id: user.id,
        firebaseUid: user.firebaseUid,
        fullName: user.fullName,
        displayName: user.displayName,
        bio: user.bio,
        country: user.country,
        preferredLanguage: user.preferredLanguage,
        timezone: timezone,
        birthYear: birthYear ?? user.birthYear,
        termsVersion: user.termsVersion,
        createdAt: user.createdAt,
      ),
    );
  }

  /// Records that the person accepted the current terms of use, the privacy
  /// policy and the use of their data, and lets the terms gate open at once.
  /// On any other answer nothing changes here (OQ-078).
  Future<TermsAcceptance> acceptTerms() async {
    final sessionId = state.sessionId;
    final user = state.user;
    if (sessionId == null || user == null) return TermsAcceptance.failed;
    try {
      final token = await _requireFirebaseIDToken();
      if (token == null) return TermsAcceptance.failed;
      await _apiClient.acceptTerms(
          firebaseIdToken: token,
          sessionId: sessionId,
          version: currentTermsVersion);
    } on DioException catch (e) {
      return _isUnknownTermsVersion(e)
          ? TermsAcceptance.outdatedApp
          : TermsAcceptance.failed;
    } catch (_) {
      return TermsAcceptance.failed;
    }
    final current = state.user;
    if (!mounted || state.sessionId != sessionId || current?.id != user.id) {
      return TermsAcceptance.failed;
    }
    state = state.copyWith(
      user: BackendUser(
        id: current!.id,
        firebaseUid: current.firebaseUid,
        fullName: current.fullName,
        displayName: current.displayName,
        bio: current.bio,
        country: current.country,
        preferredLanguage: current.preferredLanguage,
        timezone: current.timezone,
        birthYear: current.birthYear,
        termsVersion: currentTermsVersion,
        createdAt: current.createdAt,
      ),
    );
    return TermsAcceptance.accepted;
  }

  bool _isUnknownTermsVersion(DioException e) {
    final data = e.response?.data;
    final error = data is Map<String, dynamic> ? data['error'] : null;
    return e.response?.statusCode == 422 &&
        error is Map<String, dynamic> &&
        error['code'] == 'ERR_TERMS_VERSION_UNKNOWN';
  }

  Future<String?> _requireFirebaseIDToken() async {
    final firebaseUser = _firebaseAuth.currentUser;
    if (firebaseUser == null) {
      return null;
    }
    return firebaseUser.getIdToken();
  }

  Future<bool> _markFcmCleanupPending() async {
    _fcmCleanupPending = true;
    try {
      await _secureStorage.write(key: _fcmCleanupPendingKey, value: '1');
      return true;
    } catch (_) {
      // Keep the in-memory guard if persistent storage is unavailable.
      return false;
    }
  }

  Future<void> _clearFcmCleanupPending() async {
    try {
      await _secureStorage.delete(key: _fcmCleanupPendingKey);
      _fcmCleanupPending = false;
    } catch (_) {
      _fcmCleanupPending = true;
    }
  }

  Future<void> _deletePushToken() async {
    // ignore: deprecated_member_use
    final deletion = _firebaseMessaging.deleteToken();
    try {
      await deletion.timeout(_firebaseWait);
    } on TimeoutException {
      // Ending late, it may take away the token of whoever is signed in then.
      unawaited(deletion.then((_) => registerCurrentFcmToken(),
          onError: (Object _) {}));
      rethrow;
    }
  }

  Future<bool> _prepareFcmForNewSession() async {
    try {
      final pending = await _secureStorage.read(key: _localCleanupPendingKey);
      if (pending != null) {
        _cleanupUserId =
            pending.startsWith('user:') ? pending.substring(5) : null;
        _localCleanupPending = true;
      }
    } catch (_) {
      if (mounted) {
        state = state.copyWith(
            isLoading: false, errorMessage: authLocalCleanupError);
      }
      return false;
    }
    if (_localCleanupPending) {
      await _clearLocalSession();
      if (_localCleanupPending) return false;
    }
    try {
      final pending = _restorationUncertain ||
          _fcmCleanupPending ||
          await _secureStorage.read(key: _fcmCleanupPendingKey) != null;
      if (pending) {
        await _deletePushToken();
        await _clearFcmCleanupPending();
        if (_fcmCleanupPending) throw StateError('cleanup marker unavailable');
        _restorationUncertain = false;
      }
      return true;
    } on FirebaseException {
      // Deleting the token asks Google's server; the usual cause is that the
      // phone has no connection, and the plugin gives no code for that.
      if (mounted) {
        state = state.copyWith(isLoading: false, errorMessage: offlineErrorKey);
      }
      return false;
    } catch (_) {
      if (mounted) {
        state =
            state.copyWith(isLoading: false, errorMessage: authFcmCleanupError);
      }
      return false;
    }
  }

  Future<void> registerCurrentFcmToken([String? firebaseIdToken]) async {
    if (!mounted || !state.isAuthenticated || state.isLoading) return;
    final registration = Completer<void>();
    _tokenRegistrations.add(registration);
    try {
      await _tokenRemoval?.future;
      if (!mounted || !state.isAuthenticated || state.isLoading) return;
      final idToken = firebaseIdToken ??
          await _requireFirebaseIDToken().timeout(_firebaseWait);
      if (idToken == null || idToken.isEmpty) return;
      final fcmToken =
          // ignore: deprecated_member_use
          await _firebaseMessaging.getToken().timeout(_firebaseWait);
      if (fcmToken == null || fcmToken.isEmpty) return;
      final sessionId = state.sessionId;
      if (sessionId == null) return;
      if (!await _markFcmCleanupPending()) return;
      await _apiClient.registerFcmToken(
        firebaseIdToken: idToken,
        sessionId: sessionId,
        token: fcmToken,
        platform: Platform.isIOS ? 'ios' : 'android',
      );
    } on DioException {
      // Restoration retries on the next launch; refresh retries with a new token.
    } on FirebaseException {
      // FCM can be unavailable while Firebase Auth remains usable.
    } catch (_) {
      // Do not register when the cleanup marker cannot be persisted.
    } finally {
      _tokenRegistrations.remove(registration);
      registration.complete();
    }
  }

  Future<void> _clearLocalSession() async {
    if (_localCleanup case final cleanup?) {
      await cleanup.future;
      return;
    }
    final cleanup = Completer<void>();
    _localCleanup = cleanup;
    _cleanupUserId ??= state.user?.id;
    _localCleanupPending = true;
    try {
      final existing = await _secureStorage.read(key: _localCleanupPendingKey);
      if (existing != null && existing.startsWith('user:')) {
        _cleanupUserId = existing.substring(5);
      }
      _cleanupUserId ??= await _secureStorage.read(key: _sessionOwnerKey);
      // Unknown legacy owners' drafts cannot be safely attributed or removed.
      await _secureStorage.write(
          key: _localCleanupPendingKey,
          value: _cleanupUserId == null ? 'none' : 'user:$_cleanupUserId');
    } catch (_) {
      if (mounted) {
        state = state.copyWith(
            status:
                state.status == AuthStatus.unknown && state.sessionId == null
                    ? AuthStatus.unauthenticated
                    : state.status,
            isLoading: false,
            errorMessage: authLocalCleanupError);
      }
      _localCleanup = null;
      cleanup.complete();
      return;
    }
    final reason = _hasSignInEnded ? sessionMissingErrorKey : null;
    if (mounted) {
      state =
          AuthState(status: AuthStatus.unauthenticated, errorMessage: reason);
    }
    var failed = false;
    try {
      final userId = _cleanupUserId;
      if (userId != null) {
        try {
          await PendingMessageStore(_secureStorage, userId: userId).clear();
        } catch (_) {
          failed = true;
        }
      }
      try {
        await _secureStorage.delete(key: _sessionIdKey);
      } catch (_) {
        failed = true;
      }
      try {
        await _firebaseAuth.signOut();
      } catch (_) {
        failed = true;
      }
      try {
        await _secureStorage.delete(key: _sessionOwnerKey);
      } catch (_) {
        failed = true;
      }
      if (!failed) {
        try {
          await _secureStorage.delete(key: _localCleanupPendingKey);
        } catch (_) {
          failed = true;
        }
      }
      if (!failed) _cleanupUserId = null;
      _localCleanupPending = failed;
      if (mounted) {
        state = AuthState(
            status: AuthStatus.unauthenticated,
            errorMessage: failed ? authLocalCleanupError : reason);
      }
    } finally {
      _localCleanup = null;
      cleanup.complete();
    }
  }

  Future<void> _handleDioError(DioException e) async {
    if (e.response?.statusCode == 401) {
      await _clearLocalSession();
      if (mounted && state.errorMessage == null) {
        // The server does not know this sign-in. Like the web app, the form
        // must not say which part was wrong.
        state = state.copyWith(errorMessage: 'invalid-credential');
      }
      return;
    }

    state = state.copyWith(
      isLoading: false,
      errorMessage: requestErrorKey(e),
    );
  }

  @override
  void dispose() {
    unawaited(_tokenRefreshSubscription.cancel());
    unawaited(_signInSubscription.cancel());
    super.dispose();
  }

  BackendSessionResponse? _sessionFromConflictReplay(DioException e) {
    if (e.response?.statusCode != 409) {
      return null;
    }
    final data = e.response?.data;
    if (data is! Map<String, dynamic>) {
      return null;
    }
    if (!data.containsKey('session_id') ||
        !data.containsKey('expires_at') ||
        !data.containsKey('user')) {
      return null;
    }
    try {
      return BackendSessionResponse.fromJson(data);
    } catch (_) {
      return null;
    }
  }
}

final firebaseAuthProvider = Provider<FirebaseAuth>((ref) {
  return FirebaseAuth.instance;
});

final firebaseMessagingProvider = Provider<FirebaseMessaging>((ref) {
  return FirebaseMessaging.instance;
});

final flutterSecureStorageProvider = Provider<FlutterSecureStorage>((ref) {
  // Values that the phone can no longer decrypt are deleted (resetOnError), so
  // the person signs in again instead of being locked out of the app.
  return const FlutterSecureStorage(
      aOptions: AndroidOptions(resetOnError: true));
});

final authControllerProvider = StateNotifierProvider<AuthController, AuthState>(
  (ref) {
    return AuthController(
      apiClient: ref.watch(authApiClientProvider),
      firebaseAuth: ref.watch(firebaseAuthProvider),
      firebaseMessaging: ref.watch(firebaseMessagingProvider),
      secureStorage: ref.watch(flutterSecureStorageProvider),
    );
  },
);
