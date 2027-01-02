import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import 'identity_provider.dart';

const _kinds = {
  'network-request-failed': IdentityFailureKind.offline,
  'invalid-credential': IdentityFailureKind.wrongCredentials,
  'invalid-login-credentials': IdentityFailureKind.wrongCredentials,
  'INVALID_LOGIN_CREDENTIALS': IdentityFailureKind.wrongCredentials,
  'wrong-password': IdentityFailureKind.wrongCredentials,
  'invalid-email': IdentityFailureKind.invalidEmail,
  'weak-password': IdentityFailureKind.weakPassword,
  'email-already-in-use': IdentityFailureKind.emailInUse,
  'too-many-requests': IdentityFailureKind.tooManyRequests,
  'user-disabled': IdentityFailureKind.disabled,
  'user-not-found': IdentityFailureKind.ended,
  'user-token-expired': IdentityFailureKind.ended,
  'invalid-user-token': IdentityFailureKind.ended,
  'user-mismatch': IdentityFailureKind.otherAccount,
};

/// The only file that knows the sign-in provider: its library and its error
/// codes (ADR-049).
class FirebaseIdentity implements Identity {
  FirebaseIdentity([FirebaseAuth? auth])
      : _auth = auth ?? FirebaseAuth.instance;

  final FirebaseAuth _auth;

  @override
  Stream<SignedInPerson?> get changes =>
      _auth.authStateChanges().map(_person).handleError(
            (Object error) => throw _failure(error as FirebaseException),
            test: (error) => error is FirebaseException,
          );

  @override
  SignedInPerson? get current => _person(_auth.currentUser);

  @override
  Future<String?> token({bool fresh = false}) =>
      _attempt(() async => _auth.currentUser?.getIdToken(fresh));

  @override
  Future<void> signInWithPassword({
    required String email,
    required String password,
  }) =>
      _attempt(
        () =>
            _auth.signInWithEmailAndPassword(email: email, password: password),
        // An unknown email reads as a wrong password, so the form never tells
        // which accounts exist.
        unknownPerson: IdentityFailureKind.wrongCredentials,
      );

  @override
  Future<void> registerWithPassword({
    required String email,
    required String password,
  }) =>
      _attempt(
        () => _auth.createUserWithEmailAndPassword(
            email: email, password: password),
      );

  @override
  Future<void> sendPasswordReset({
    required String email,
    required String languageCode,
  }) =>
      _attempt(() async {
        await _auth.setLanguageCode(languageCode);
        await _auth.sendPasswordResetEmail(email: email);
      });

  @override
  Future<void> confirmWithPassword(String password) => _attempt(() async {
        final user = _auth.currentUser;
        if (user == null) {
          throw const IdentityFailure(IdentityFailureKind.ended);
        }
        await user.reauthenticateWithCredential(
          EmailAuthProvider.credential(
              email: user.email ?? '', password: password),
        );
      });

  @override
  Future<void> signOut() => _attempt(_auth.signOut);

  static SignedInPerson? _person(User? user) =>
      user == null ? null : SignedInPerson(id: user.uid);

  static Future<T> _attempt<T>(
    Future<T> Function() action, {
    IdentityFailureKind unknownPerson = IdentityFailureKind.ended,
  }) async {
    try {
      return await action();
    } on FirebaseException catch (error, stack) {
      Error.throwWithStackTrace(
          error.code == 'user-not-found'
              ? IdentityFailure(unknownPerson)
              : _failure(error),
          stack);
    }
  }

  static IdentityFailure _failure(FirebaseException error) {
    final kind = _kinds[error.code] ?? IdentityFailureKind.unknown;
    if (kDebugMode && kind == IdentityFailureKind.unknown) {
      // Only the code: the error itself can carry the email.
      debugPrint('Sign-in provider: ${error.code}');
    }
    return IdentityFailure(kind);
  }
}
