import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/identity/identity_provider.dart';
import 'package:halaqaty_mobile/features/auth/application/password_reset_controller.dart';

import '../../../helpers/fake_identity.dart';

void main() {
  group('PasswordResetController', () {
    late FakeIdentity auth;
    late PasswordResetController controller;

    setUp(() {
      auth = FakeIdentity();
      controller = PasswordResetController(identity: auth);
    });

    Future<void> send({String languageCode = 'ar'}) =>
        controller.send(email: 'a@b.com', languageCode: languageCode);

    for (final language in ['ar', 'en']) {
      test('the email is asked for in the app language ($language)', () async {
        addTearDown(controller.dispose);
        await send(languageCode: language);

        expect(auth.requestedEmails, ['a@b.com']);
        expect(auth.requestedLanguages, [language]);
        expect(controller.state, PasswordResetStatus.sent);
      });
    }

    for (final (failure, status) in [
      // Whether the email has an account must not show.
      (IdentityFailureKind.ended, PasswordResetStatus.sent),
      (IdentityFailureKind.disabled, PasswordResetStatus.sent),
      (IdentityFailureKind.invalidEmail, PasswordResetStatus.invalidEmail),
      (IdentityFailureKind.offline, PasswordResetStatus.offline),
      (
        IdentityFailureKind.tooManyRequests,
        PasswordResetStatus.tooManyRequests
      ),
      (IdentityFailureKind.unknown, PasswordResetStatus.failed),
    ]) {
      test('the answer ${failure.name} becomes ${status.name}', () async {
        addTearDown(controller.dispose);
        auth.resetFailure = failure;
        await send();

        expect(controller.state, status);
      });
    }

    test('a second request while one is being sent is ignored', () async {
      addTearDown(controller.dispose);
      auth.resetBarrier = Completer<void>();
      final first = send();
      await send();
      expect(controller.state, PasswordResetStatus.sending);
      auth.resetBarrier!.complete();
      await first;

      expect(auth.requestedEmails, hasLength(1));
    });

    test('leaving the screen while sending is safe', () async {
      auth.resetBarrier = Completer<void>();
      final request = send();
      controller.dispose();
      auth.resetBarrier!.complete();

      await expectLater(request, completes);
    });
  });
}
