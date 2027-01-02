import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/app/app_locale_controller.dart';
import 'package:halaqaty_mobile/app/router.dart';
import 'package:halaqaty_mobile/core/identity/identity_provider.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/auth/presentation/password_reset_screen.dart';

import '../../helpers/fake_identity.dart';
import '../../helpers/halaqaty_test_app.dart';
import '../../helpers/stub_auth_notifier.dart';

const _emailField = Key('passwordResetEmailField');
const _sendButton = Key('passwordResetSendButton');

const _sentArabic =
    'إذا كان لهذا البريد حساب، فستصلك رسالة فيها رابط لاختيار كلمة مرور جديدة.';
const _sentEnglish =
    'If this email has an account, you will get a message with a link to choose a new password.';

/// Opens Sign in on the app's own router and follows "Forgot password?".
Future<void> _openReset(
  WidgetTester tester,
  FakeIdentity auth, {
  bool rtl = false,
  String typedEmail = '',
  double textScale = 1,
}) async {
  final router = buildHalaqatyRouter(AuthStatus.unauthenticated);
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      authControllerProvider.overrideWith((_) => StubAuthNotifier()),
      identityProvider.overrideWithValue(auth),
      platformLocaleProvider.overrideWithValue(Locale(rtl ? 'ar' : 'en')),
    ],
    child: HalaqatyTestApp.router(
      routerConfig: router,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: Directionality(
          textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
          child: child!,
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  unawaited(router.push('/login'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const Key('emailField')), typedEmail);
  await _tap(tester, const Key('forgotPasswordLink'));
}

Future<void> _tap(WidgetTester tester, Key key) async {
  await tester.ensureVisible(find.byKey(key));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(key));
  await tester.pumpAndSettle();
}

String _typed(WidgetTester tester, Key key) =>
    tester.widget<TextFormField>(find.byKey(key)).controller!.text;

void main() {
  for (final (rtl, link, sent) in [
    (true, 'نسيت كلمة المرور؟', _sentArabic),
    (false, 'Forgot password?', _sentEnglish),
  ]) {
    testWidgets(
        'the typed email is carried over and the answer names no account '
        '(${rtl ? 'Arabic' : 'English'})', (tester) async {
      final auth = FakeIdentity();
      await _openReset(tester, auth, rtl: rtl, typedEmail: ' a@b.com ');
      expect(_typed(tester, _emailField), 'a@b.com');

      await _tap(tester, _sendButton);

      expect(auth.requestedEmails, ['a@b.com']);
      expect(auth.requestedLanguages, [rtl ? 'ar' : 'en']);
      expect(find.text(sent), findsOneWidget);

      await _tap(tester, const Key('passwordResetBackToLogin'));
      expect(find.text(link), findsOneWidget);
      expect(find.byKey(const Key('passwordField')), findsOneWidget);
    });
  }

  testWidgets('offers the addresses saved on the phone', (tester) async {
    await _openReset(tester, FakeIdentity());

    final field = tester.widget<EditableText>(find.descendant(
        of: find.byKey(const Key('passwordResetEmailField')),
        matching: find.byType(EditableText)));
    expect(field.autofillHints, [AutofillHints.email]);
  });

  testWidgets('the typed email never appears in the route address',
      (tester) async {
    await _openReset(tester, FakeIdentity(), typedEmail: 'a@b.com');
    expect(_typed(tester, _emailField), 'a@b.com');

    final screen = tester.element(find.byType(PasswordResetScreen));
    expect(GoRouterState.of(screen).uri.toString(), passwordResetPath);
    expect(GoRouter.of(screen).routeInformationProvider.value.uri.toString(),
        isNot(contains('b.com')));
  });

  testWidgets('the answer is announced to screen readers', (tester) async {
    await _openReset(tester, FakeIdentity(), typedEmail: 'a@b.com');
    await _tap(tester, _sendButton);

    expect(tester.getSemantics(find.text(_sentEnglish)),
        isSemantics(label: _sentEnglish, isLiveRegion: true));
  });

  testWidgets('an email with no account gets the same answer', (tester) async {
    final auth = FakeIdentity()..resetFailure = IdentityFailureKind.ended;
    await _openReset(tester, auth, typedEmail: 'nobody@b.com');
    await _tap(tester, _sendButton);

    expect(find.text(_sentEnglish), findsOneWidget);
    expect(find.byKey(const Key('halaqatyErrorSnackBar')), findsNothing);
  });

  for (final (email, message) in [
    ('', 'البريد مطلوب'),
    ('not-an-email', 'اكتب بريدًا إلكترونيًا صحيحًا'),
  ]) {
    testWidgets('"$email" is refused beside the field and nothing is sent',
        (tester) async {
      final auth = FakeIdentity();
      await _openReset(tester, auth, rtl: true, typedEmail: email);
      await _tap(tester, _sendButton);

      expect(find.text(message), findsOneWidget);
      expect(auth.requestedEmails, isEmpty);
    });
  }

  for (final (failure, arabic, english) in [
    (
      IdentityFailureKind.invalidEmail,
      'اكتب بريدًا إلكترونيًا صحيحًا',
      'Enter a valid email address',
    ),
    (
      IdentityFailureKind.offline,
      'لا يوجد اتصال بالإنترنت. حاول مرة أخرى.',
      'There is no internet connection. Try again.',
    ),
    (
      IdentityFailureKind.tooManyRequests,
      'طلبات كثيرة. انتظر قليلًا ثم حاول مرة أخرى.',
      'Too many requests. Wait a while, then try again.',
    ),
    (
      IdentityFailureKind.unknown,
      'تعذر إرسال الرسالة. حاول مرة أخرى.',
      'We could not send the message. Try again.',
    ),
  ]) {
    for (final rtl in [true, false]) {
      testWidgets(
          '${failure.name} is explained, and the email stays for another try '
          '(${rtl ? 'Arabic' : 'English'})', (tester) async {
        final auth = FakeIdentity()..resetFailure = failure;
        await _openReset(tester, auth, rtl: rtl, typedEmail: 'a@b.com');
        await _tap(tester, _sendButton);

        expect(find.text(rtl ? arabic : english), findsOneWidget);
        expect(_typed(tester, _emailField), 'a@b.com');

        auth.resetFailure = null;
        await _tap(tester, _sendButton);
        expect(find.text(rtl ? _sentArabic : _sentEnglish), findsOneWidget);
        expect(find.text(rtl ? arabic : english), findsNothing);
      });
    }
  }

  testWidgets('the button waits while the request is being sent',
      (tester) async {
    final auth = FakeIdentity()..resetBarrier = Completer<void>();
    await _openReset(tester, auth, typedEmail: 'a@b.com');
    await tester.tap(find.byKey(_sendButton));
    await tester.pump();

    expect(
        tester.widget<FilledButton>(find.byKey(_sendButton)).onPressed, isNull);
    expect(find.bySemanticsLabel('Sending'), findsOneWidget);

    auth.resetBarrier!.complete();
    await tester.pumpAndSettle();
    expect(find.text(_sentEnglish), findsOneWidget);
  });

  testWidgets('a mistyped email can be corrected after the answer',
      (tester) async {
    final auth = FakeIdentity();
    await _openReset(tester, auth, typedEmail: 'a@c.com');
    await _tap(tester, _sendButton);
    await _tap(tester, const Key('passwordResetAnotherEmail'));
    await tester.enterText(find.byKey(_emailField), 'a@b.com');
    await _tap(tester, _sendButton);

    expect(auth.requestedEmails, ['a@c.com', 'a@b.com']);
  });

  testWidgets('both states fit a 320 dp phone with 200% text', (tester) async {
    tester.view
      ..physicalSize = const Size(320, 640)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _openReset(tester, FakeIdentity(),
        rtl: true, typedEmail: 'a.long.address@example.com', textScale: 2);
    await _tap(tester, _sendButton);

    expect(find.text(_sentArabic), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
