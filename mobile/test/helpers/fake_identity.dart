import 'dart:async';

import 'package:halaqaty_mobile/core/identity/identity_provider.dart';

const signedInPerson = SignedInPerson(id: 'firebase-me');

/// The sign-in provider of the tests. Its password is always `secret` when the
/// person confirms with it, and it sends no email.
class FakeIdentity implements Identity {
  FakeIdentity({this.current = signedInPerson, List<String>? log})
      : log = log ?? [];

  final List<String> log;

  @override
  SignedInPerson? current;

  final _changes = StreamController<SignedInPerson?>.broadcast();

  /// Starts with the present person, as the provider does.
  @override
  Stream<SignedInPerson?> get changes async* {
    yield current;
    yield* _changes.stream;
  }

  void announce(SignedInPerson? person) => _changes.add(person);

  void failChanges() => _changes.addError(StateError('stream failed'));

  /// The provider learned that the sign-in is over, and forgot the person.
  void end() {
    current = null;
    announce(null);
  }

  String bearer = 'token';

  /// Answers in place of [bearer], when set.
  Future<String>? heldToken;
  IdentityFailureKind? tokenFailure;

  @override
  Future<String?> token({bool fresh = false}) async {
    if (current == null) return null;
    log.add('getIdToken:$bearer');
    if (tokenFailure case final kind?) throw IdentityFailure(kind);
    return fresh ? 'fresh-$bearer' : await (heldToken ?? Future.value(bearer));
  }

  /// Who signs in next.
  SignedInPerson nextPerson = signedInPerson;

  /// Refuses signing in and registering, when set.
  IdentityFailureKind? signInFailure;

  @override
  Future<void> signInWithPassword(
      {required String email, required String password}) async {
    log.add('signIn:$email');
    if (signInFailure case final kind?) throw IdentityFailure(kind);
    current = nextPerson;
    announce(current);
  }

  @override
  Future<void> registerWithPassword(
          {required String email, required String password}) =>
      signInWithPassword(email: email, password: password);

  /// Refuses the reset message, when set.
  IdentityFailureKind? resetFailure;

  /// Holds the answer about the reset message, when set.
  Completer<void>? resetBarrier;
  final requestedEmails = <String>[];
  final requestedLanguages = <String>[];

  @override
  Future<void> sendPasswordReset(
      {required String email, required String languageCode}) async {
    requestedEmails.add(email);
    requestedLanguages.add(languageCode);
    await resetBarrier?.future;
    if (resetFailure case final kind?) throw IdentityFailure(kind);
  }

  Duration confirmationTime = Duration.zero;

  /// Replaces the password check, when set.
  FutureOr<void> Function()? onConfirm;

  @override
  Future<void> confirmWithPassword(String password) async {
    if (current == null) {
      throw const IdentityFailure(IdentityFailureKind.ended);
    }
    // A real check is never finished within the same frame.
    await Future<void>.delayed(confirmationTime);
    if (onConfirm case final check?) {
      await check();
    } else if (password != 'secret') {
      throw const IdentityFailure(IdentityFailureKind.wrongCredentials);
    }
  }

  bool failSignOut = false;

  @override
  Future<void> signOut() async {
    log.add('signOut');
    if (failSignOut) throw StateError('sign-out failed');
    if (current != null) end();
  }
}
