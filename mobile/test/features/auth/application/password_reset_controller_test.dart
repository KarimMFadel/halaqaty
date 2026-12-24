import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/auth/application/password_reset_controller.dart';

import '../../../helpers/fake_password_reset_auth.dart';

void main() {
  group('PasswordResetController', () {
    late FakePasswordResetAuth auth;
    late PasswordResetController controller;

    setUp(() {
      auth = FakePasswordResetAuth();
      controller = PasswordResetController(firebaseAuth: auth);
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

    for (final (code, status) in [
      // Whether the email has an account must not show.
      ('user-not-found', PasswordResetStatus.sent),
      ('user-disabled', PasswordResetStatus.sent),
      ('invalid-email', PasswordResetStatus.invalidEmail),
      ('network-request-failed', PasswordResetStatus.offline),
      ('too-many-requests', PasswordResetStatus.tooManyRequests),
      ('internal-error', PasswordResetStatus.failed),
    ]) {
      test('Firebase answer $code becomes ${status.name}', () async {
        addTearDown(controller.dispose);
        auth.errorCode = code;
        await send();

        expect(controller.state, status);
      });
    }

    test('a second request while one is being sent is ignored', () async {
      addTearDown(controller.dispose);
      auth.barrier = Completer<void>();
      final first = send();
      await send();
      expect(controller.state, PasswordResetStatus.sending);
      auth.barrier!.complete();
      await first;

      expect(auth.requestedEmails, hasLength(1));
    });

    test('leaving the screen while sending is safe', () async {
      auth.barrier = Completer<void>();
      final request = send();
      controller.dispose();
      auth.barrier!.complete();

      await expectLater(request, completes);
    });
  });
}
