import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/identity/firebase_identity.dart';
import 'package:halaqaty_mobile/core/identity/identity_provider.dart';

/// Records what the app asks of Firebase. Set [refusal] to refuse everything.
class _Firebase extends Fake implements FirebaseAuth {
  final calls = <String>[];
  String? refusal;

  @override
  late User? currentUser = _User(this);

  void answer(String call) {
    calls.add(call);
    if (refusal case final code?) throw FirebaseAuthException(code: code);
  }

  @override
  Stream<User?> authStateChanges() => refusal == null
      ? Stream.fromIterable([currentUser, null])
      : Stream.error(FirebaseAuthException(code: refusal!));

  @override
  Future<UserCredential> signInWithEmailAndPassword(
      {required String email, required String password}) async {
    answer('sign in $email $password');
    return _Credential();
  }

  @override
  Future<UserCredential> createUserWithEmailAndPassword(
      {required String email, required String password}) async {
    answer('register $email $password');
    return _Credential();
  }

  @override
  Future<void> setLanguageCode(String? languageCode) async =>
      calls.add('language $languageCode');

  @override
  Future<void> sendPasswordResetEmail(
          {required String email,
          ActionCodeSettings? actionCodeSettings}) async =>
      answer('reset $email');

  @override
  Future<void> signOut() async => answer('sign out');
}

class _User extends Fake implements User {
  _User(this._firebase);

  final _Firebase _firebase;

  @override
  String get uid => 'person-1';

  @override
  String? get email => 'a@b.com';

  @override
  Future<String?> getIdToken([bool forceRefresh = false]) async {
    _firebase.answer('token');
    return forceRefresh ? 'renewed' : 'stored';
  }

  @override
  Future<UserCredential> reauthenticateWithCredential(
      AuthCredential credential) async {
    final EmailAuthCredential(:email, :password) =
        credential as EmailAuthCredential;
    _firebase.answer('confirm $email $password');
    return _Credential();
  }
}

class _Credential extends Fake implements UserCredential {}

Matcher _fails(IdentityFailureKind kind) =>
    throwsA(isA<IdentityFailure>().having((error) => error.kind, 'kind', kind));

void main() {
  late _Firebase firebase;
  late Identity identity;

  setUp(() {
    firebase = _Firebase();
    identity = FirebaseIdentity(firebase);
  });

  Future<void> signIn() =>
      identity.signInWithPassword(email: 'a@b.com', password: 'secret');

  for (final (code, kind) in [
    ('network-request-failed', IdentityFailureKind.offline),
    ('invalid-credential', IdentityFailureKind.wrongCredentials),
    ('invalid-login-credentials', IdentityFailureKind.wrongCredentials),
    ('INVALID_LOGIN_CREDENTIALS', IdentityFailureKind.wrongCredentials),
    ('wrong-password', IdentityFailureKind.wrongCredentials),
    // The form must not tell which accounts exist.
    ('user-not-found', IdentityFailureKind.wrongCredentials),
    ('invalid-email', IdentityFailureKind.invalidEmail),
    ('too-many-requests', IdentityFailureKind.tooManyRequests),
    ('user-disabled', IdentityFailureKind.disabled),
    ('internal-error', IdentityFailureKind.unknown),
  ]) {
    test('$code at sign-in is ${kind.name}', () async {
      firebase.refusal = code;
      await expectLater(signIn(), _fails(kind));
    });
  }

  for (final (code, kind) in [
    ('email-already-in-use', IdentityFailureKind.emailInUse),
    ('weak-password', IdentityFailureKind.weakPassword),
  ]) {
    test('$code at registration is ${kind.name}', () async {
      firebase.refusal = code;
      await expectLater(
          identity.registerWithPassword(email: 'a@b.com', password: 'secret'),
          _fails(kind));
    });
  }

  for (final (code, kind) in [
    ('user-not-found', IdentityFailureKind.ended),
    ('user-token-expired', IdentityFailureKind.ended),
    ('invalid-user-token', IdentityFailureKind.ended),
    ('user-disabled', IdentityFailureKind.disabled),
    ('network-request-failed', IdentityFailureKind.offline),
  ]) {
    test('$code of a stored sign-in is ${kind.name}', () async {
      firebase.refusal = code;
      await expectLater(identity.token(), _fails(kind));
    });
  }

  test('only an ended or disabled sign-in is over', () {
    expect(IdentityFailureKind.values.where((kind) => kind.isSignInOver),
        [IdentityFailureKind.disabled, IdentityFailureKind.ended]);
  });

  test('with nobody signed in there is no person, token or confirmation',
      () async {
    firebase.currentUser = null;
    expect(identity.current, isNull);
    expect(await identity.token(), isNull);
    await expectLater(identity.confirmWithPassword('secret'),
        _fails(IdentityFailureKind.ended));
    expect(firebase.calls, isEmpty);
  });

  test('the person is known by the ID the server stores', () async {
    expect(identity.current?.id, 'person-1');
    final seen = await identity.changes.toList();
    expect(seen.map((person) => person?.id), ['person-1', null]);
  });

  test('a failure of the changes is neutral too', () async {
    firebase.refusal = 'user-disabled';
    await expectLater(
        identity.changes.first, _fails(IdentityFailureKind.disabled));
  });

  test('a fresh token is asked for only when wanted', () async {
    expect(await identity.token(), 'stored');
    expect(await identity.token(fresh: true), 'renewed');
  });

  test('confirming uses the email of the person signed in', () async {
    await identity.confirmWithPassword('secret');
    expect(firebase.calls, ['confirm a@b.com secret']);
    firebase.refusal = 'user-mismatch';
    await expectLater(identity.confirmWithPassword('secret'),
        _fails(IdentityFailureKind.otherAccount));
  });

  test('the reset message is asked for in the language of the app', () async {
    await identity.sendPasswordReset(email: 'a@b.com', languageCode: 'ar');
    expect(firebase.calls, ['language ar', 'reset a@b.com']);
  });
}
