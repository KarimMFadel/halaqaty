import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth_controller.dart';

/// Where a request for a password reset email stands.
enum PasswordResetStatus {
  editing,
  sending,

  /// Firebase accepted the request. This never says whether the email has an
  /// account (OQ-079).
  sent,
  invalidEmail,
  offline,
  tooManyRequests,
  failed,
}

/// Asks Firebase to email a password reset link. The new password is chosen on
/// Firebase's own page; the backend takes no part (FR-060).
class PasswordResetController extends StateNotifier<PasswordResetStatus> {
  PasswordResetController({required FirebaseAuth firebaseAuth})
      : _firebaseAuth = firebaseAuth,
        super(PasswordResetStatus.editing);

  final FirebaseAuth _firebaseAuth;

  /// Sends the link to [email], written in [languageCode].
  Future<void> send({
    required String email,
    required String languageCode,
  }) async {
    if (state == PasswordResetStatus.sending) return;
    state = PasswordResetStatus.sending;
    var outcome = PasswordResetStatus.failed;
    try {
      await _firebaseAuth.setLanguageCode(languageCode);
      await _firebaseAuth.sendPasswordResetEmail(email: email);
      outcome = PasswordResetStatus.sent;
    } on FirebaseException catch (error) {
      outcome = _outcomeOf(error.code);
    } finally {
      if (mounted) state = outcome;
    }
  }

  /// Returns to the form, to correct the email or ask again.
  void edit() => state = PasswordResetStatus.editing;

  static PasswordResetStatus _outcomeOf(String code) => switch (code) {
        // Firebase hides these only while its email enumeration protection is
        // on, so the app must not depend on that setting.
        'user-not-found' || 'user-disabled' => PasswordResetStatus.sent,
        'invalid-email' => PasswordResetStatus.invalidEmail,
        'network-request-failed' => PasswordResetStatus.offline,
        'too-many-requests' => PasswordResetStatus.tooManyRequests,
        _ => PasswordResetStatus.failed,
      };
}

/// Starts afresh each time the password reset screen opens.
final passwordResetControllerProvider = StateNotifierProvider.autoDispose<
    PasswordResetController, PasswordResetStatus>(
  (ref) =>
      PasswordResetController(firebaseAuth: ref.watch(firebaseAuthProvider)),
);
