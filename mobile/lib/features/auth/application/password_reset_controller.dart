import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/identity/identity_provider.dart';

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
  PasswordResetController({required Identity identity})
      : _identity = identity,
        super(PasswordResetStatus.editing);

  final Identity _identity;

  /// Sends the link to [email], written in [languageCode].
  Future<void> send({
    required String email,
    required String languageCode,
  }) async {
    if (state == PasswordResetStatus.sending) return;
    state = PasswordResetStatus.sending;
    var outcome = PasswordResetStatus.failed;
    try {
      await _identity.sendPasswordReset(
          email: email, languageCode: languageCode);
      outcome = PasswordResetStatus.sent;
    } on IdentityFailure catch (error) {
      outcome = _outcomeOf(error.kind);
    } finally {
      if (mounted) state = outcome;
    }
  }

  /// Returns to the form, to correct the email or ask again.
  void edit() => state = PasswordResetStatus.editing;

  static PasswordResetStatus _outcomeOf(IdentityFailureKind kind) =>
      switch (kind) {
        // Firebase hides these only while its email enumeration protection is
        // on, so the app must not depend on that setting.
        IdentityFailureKind.ended ||
        IdentityFailureKind.disabled =>
          PasswordResetStatus.sent,
        IdentityFailureKind.invalidEmail => PasswordResetStatus.invalidEmail,
        IdentityFailureKind.offline => PasswordResetStatus.offline,
        IdentityFailureKind.tooManyRequests =>
          PasswordResetStatus.tooManyRequests,
        _ => PasswordResetStatus.failed,
      };
}

/// Starts afresh each time the password reset screen opens.
final passwordResetControllerProvider = StateNotifierProvider.autoDispose<
    PasswordResetController, PasswordResetStatus>(
  (ref) => PasswordResetController(identity: ref.watch(identityProvider)),
);
