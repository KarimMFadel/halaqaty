import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';

/// Firebase stand-in for the password reset: records what was asked, sends no
/// email. Set [errorCode] to refuse, or [barrier] to hold the answer.
class FakePasswordResetAuth implements FirebaseAuth {
  String? errorCode;
  Completer<void>? barrier;

  final requestedEmails = <String>[];

  /// The email language in force at each request.
  final requestedLanguages = <String?>[];
  String? _language;

  @override
  Future<void> setLanguageCode(String? languageCode) async {
    _language = languageCode;
  }

  @override
  Future<void> sendPasswordResetEmail({
    required String email,
    ActionCodeSettings? actionCodeSettings,
  }) async {
    requestedEmails.add(email);
    requestedLanguages.add(_language);
    await barrier?.future;
    if (errorCode case final code?) throw FirebaseAuthException(code: code);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
