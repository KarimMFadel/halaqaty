import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'firebase_identity.dart';

/// Why a sign-in action failed, in words of this app (ADR-049). The name is
/// also a key that `errorText` understands.
enum IdentityFailureKind {
  offline,
  wrongCredentials,
  invalidEmail,
  weakPassword,
  emailInUse,
  tooManyRequests,
  disabled,

  /// The stored sign-in is over.
  ended,
  otherAccount,
  unknown;

  /// Whether the stored sign-in will never work again.
  bool get isSignInOver => this == disabled || this == ended;
}

class IdentityFailure implements Exception {
  const IdentityFailure(this.kind);

  final IdentityFailureKind kind;

  @override
  String toString() => 'IdentityFailure(${kind.name})';
}

/// The signed-in person, as the sign-in provider knows them.
class SignedInPerson {
  const SignedInPerson({required this.id});

  final String id;
}

/// Signing in, whoever provides it. Every action throws [IdentityFailure] when
/// the provider refuses it.
abstract interface class Identity {
  /// The person signed in now, or null, and then every change.
  Stream<SignedInPerson?> get changes;

  SignedInPerson? get current;

  /// The bearer token for our server, or null when nobody is signed in. Ask
  /// again for each request: a token lasts an hour.
  Future<String?> token({bool fresh = false});

  Future<void> signInWithPassword({
    required String email,
    required String password,
  });

  /// Makes a sign-in for a new person, and signs them in.
  Future<void> registerWithPassword({
    required String email,
    required String password,
  });

  Future<void> sendPasswordReset({
    required String email,
    required String languageCode,
  });

  /// Signs in again as the same person. A fresh [token] then carries it.
  Future<void> confirmWithPassword(String password);

  Future<void> signOut();
}

final identityProvider = Provider<Identity>((ref) => FirebaseIdentity());
