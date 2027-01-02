import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/core/identity/identity_provider.dart';
import 'package:halaqaty_mobile/core/localized_dates.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/profile/data/profile_api_client.dart';
import 'package:halaqaty_mobile/features/profile/presentation/account_closed_screen.dart';
import 'package:halaqaty_mobile/features/profile/presentation/account_closure_confirm_screen.dart';
import 'package:halaqaty_mobile/features/profile/presentation/account_closure_screen.dart';

import '../../helpers/account_closure_fakes.dart';
import '../../helpers/fake_identity.dart';

const _deactivate = Key('closureChoice_deactivation');
const _delete = Key('closureChoice_deletion');
const _password = Key('closurePasswordField');
const _confirm = Key('closureConfirmButton');
const _keepName = Key('closureKeepName');
const _removeName = Key('closureRemoveName');

void main() {
  late FakeClosureApi api;
  late ClosureAuthNotifier auth;

  setUp(() {
    api = FakeClosureApi();
    auth = ClosureAuthNotifier();
  });

  Future<void> open(
    WidgetTester tester, {
    bool isRtl = false,
    Brightness brightness = Brightness.light,
    double textScale = 1,
  }) async {
    final router = GoRouter(initialLocation: '/start', routes: [
      GoRoute(
        path: '/start',
        builder: (context, _) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => context.push(accountClosurePath),
              child: const Text('open'),
            ),
          ),
        ),
      ),
      GoRoute(
        path: accountClosurePath,
        builder: (_, __) => const AccountClosureScreen(),
        routes: [
          for (final kind in AccountClosureKind.values)
            GoRoute(
              path: kind.name,
              builder: (_, __) => AccountClosureConfirmScreen(kind: kind),
            ),
        ],
      ),
      GoRoute(
        path: accountClosedPath,
        builder: (_, __) => const AccountClosedScreen(),
      ),
      GoRoute(path: '/welcome', builder: (_, __) => const Text('welcome')),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authControllerProvider.overrideWith((_) => auth),
        identityProvider.overrideWithValue(FakeIdentity()
          ..confirmationTime = const Duration(milliseconds: 100)),
        profileApiClientProvider.overrideWithValue(api),
      ],
      child: MaterialApp.router(
        theme: brightness == Brightness.light
            ? halaqatyLightTheme()
            : halaqatyDarkTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: Directionality(
            textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
            child: child!,
          ),
        ),
        routerConfig: router,
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Key key) async {
    await tester.ensureVisible(find.byKey(key));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(key));
    await tester.pumpAndSettle();
  }

  Future<void> submit(WidgetTester tester, {String password = 'secret'}) async {
    await tester.ensureVisible(find.byKey(_password));
    await tester.enterText(find.byKey(_password), password);
    // Let the field finish scrolling to its cursor first.
    await tester.pumpAndSettle();
    await tap(tester, _confirm);
  }

  Finder inList(String key, String text) =>
      find.descendant(of: find.byKey(Key(key)), matching: find.text(text));

  group('choosing', () {
    testWidgets('pausing and deleting are separate and equally large',
        (tester) async {
      await open(tester);
      expect(tester.getSize(find.byKey(_deactivate)),
          tester.getSize(find.byKey(_delete)));
      expect(find.textContaining('Nothing is erased'), findsOneWidget);
      expect(find.textContaining('You have 30 days'), findsOneWidget);
      expect(find.byKey(_password), findsNothing);

      await tap(tester, _deactivate);
      expect(find.text('None of your data is erased.'), findsOneWidget);
      expect(find.text('What is erased'), findsNothing);
    });

    testWidgets('teachers and supervisors see why they cannot continue',
        (tester) async {
      api.status = const AccountClosureStatus(
          isAvailable: false, isInLiveSession: false, askKeepName: false);
      await open(tester);
      expect(find.textContaining('not available to teachers and supervisors'),
          findsOneWidget);
      await tap(tester, _delete);
      expect(find.byType(AccountClosureConfirmScreen), findsNothing);
    });

    testWidgets('a failed load keeps the choices off until retry works',
        (tester) async {
      api.statusError = connectionFailure(DioExceptionType.connectionError);
      await open(tester);
      await tap(tester, _delete);
      expect(find.byType(AccountClosureConfirmScreen), findsNothing);

      api.statusError = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      await tap(tester, _delete);
      expect(find.byType(AccountClosureConfirmScreen), findsOneWidget);
    });
  });

  group('closing', () {
    testWidgets('leaving before the last tap changes nothing', (tester) async {
      await open(tester);
      await tap(tester, _delete);
      await tester.enterText(find.byKey(_password), 'secret');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(_delete), findsOneWidget);
      expect(api.requests, isEmpty);
    });

    testWidgets('a deletion shows the server date and never says deleted',
        (tester) async {
      await open(tester);
      await tap(tester, _delete);
      final scheme = Theme.of(tester.element(find.byKey(_confirm))).colorScheme;
      expect(
          tester
              .widget<FilledButton>(find.byKey(_confirm))
              .style
              ?.backgroundColor
              ?.resolve({}),
          scheme.error);
      final estimate = localizedFullDate(
          DateTime.now().add(const Duration(days: 30)), false);
      expect(find.textContaining(estimate), findsOneWidget);

      await submit(tester);

      expect(find.text('Your account is closed'), findsOneWidget);
      expect(find.textContaining('January 19, 2027'), findsOneWidget);
      expect(find.textContaining('3:05\u00A0PM'), findsOneWidget);
      expect(find.textContaining(RegExp('deleted', caseSensitive: false)),
          findsNothing);
      expect(auth.ended, ['closed session-1']);

      await tap(tester, const Key('accountClosedDone'));
      expect(find.text('welcome'), findsOneWidget);
    });

    testWidgets('a deactivation says how to come back, without a date',
        (tester) async {
      await open(tester);
      await tap(tester, _deactivate);
      await submit(tester);
      expect(api.requests.single.kind, AccountClosureKind.deactivation);
      expect(find.text('Your account is deactivated'), findsOneWidget);
      expect(find.textContaining('Nothing was erased'), findsOneWidget);
    });

    testWidgets('while closing, the form and Back are locked', (tester) async {
      api.hold = Completer<void>();
      await open(tester);
      await tap(tester, _delete);
      await tester.enterText(find.byKey(_password), 'secret');
      await tester.ensureVisible(find.byKey(_confirm));
      await tester.tap(find.byKey(_confirm));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();

      expect(
          tester.widget<FilledButton>(find.byKey(_confirm)).enabled, isFalse);
      expect(tester.widget<TextField>(find.byKey(_password)).enabled, isFalse);
      await tester.pageBack();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(AccountClosureConfirmScreen), findsOneWidget);

      api.hold!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(AccountClosedScreen), findsOneWidget);
    });

    testWidgets('a failed local sign-out asks to restart and stays here',
        (tester) async {
      auth.failCleanup = true;
      await open(tester);
      await tap(tester, _deactivate);
      await submit(tester);
      expect(find.textContaining('Restart the app'), findsOneWidget);
      await tap(tester, const Key('accountClosedDone'));
      expect(find.byType(AccountClosedScreen), findsOneWidget);
    });

    testWidgets('a lost answer, then a refused session, says to check',
        (tester) async {
      api.answers.addAll([
        connectionFailure(DioExceptionType.receiveTimeout),
        refusal(401, 'ERR_UNAUTHORIZED'),
      ]);
      await open(tester);
      await tap(tester, _deactivate);
      await submit(tester);
      expect(find.textContaining('we do not know if this finished'),
          findsOneWidget);
      await submit(tester);
      expect(find.text('Check your account'), findsOneWidget);
      expect(find.textContaining('Signing in makes it active again'),
          findsOneWidget);
    });
  });

  group('a refusal is explained and can be tried again', () {
    for (final (error, message) in [
      (refusal(409, 'ERR_ACCOUNT_IN_SESSION'), 'You are in a live session'),
      (refusal(409, 'ERR_CIRCLES_UNSETTLED'), 'Your circles changed'),
      (refusal(409, 'ERR_CONFLICT'), 'not available to teachers'),
      (refusal(503, 'ERR_SERVICE_UNAVAILABLE'), 'Nothing changed. Try again'),
      (refusal(401, 'ERR_UNAUTHORIZED'), 'Enter your password again'),
    ]) {
      testWidgets(message, (tester) async {
        api.answers.add(error);
        await open(tester);
        await tap(tester, _delete);
        await submit(tester);
        expect(find.textContaining(message), findsOneWidget);
        expect(auth.ended, isEmpty);

        await submit(tester);
        expect(find.byType(AccountClosedScreen), findsOneWidget);
      });
    }

    testWidgets('wrong password, beside the field', (tester) async {
      await open(tester);
      await tap(tester, _delete);
      await submit(tester, password: 'wrong');
      final field = tester.widget<TextField>(find.byKey(_password));
      expect(field.decoration?.errorText, 'The password is not correct.');
      expect(field.focusNode?.hasFocus, isTrue);
      expect(api.requests, isEmpty);
    });

    testWidgets('a live session is mentioned before trying', (tester) async {
      api.status = const AccountClosureStatus(
          isAvailable: true, isInLiveSession: true, askKeepName: false);
      await open(tester);
      await tap(tester, _delete);
      expect(find.textContaining('You are in a live session'), findsOneWidget);
    });
  });

  group('the name question', () {
    setUp(() => api.status = const AccountClosureStatus(
        isAvailable: true, isInLiveSession: false, askKeepName: true));

    testWidgets('is absent for a person who wrote nothing about others',
        (tester) async {
      api.status = const AccountClosureStatus(
          isAvailable: true, isInLiveSession: false, askKeepName: false);
      await open(tester);
      await tap(tester, _delete);
      expect(find.byKey(_keepName), findsNothing);
      expect(find.textContaining('you wrote for your students'), findsNothing);
    });

    testWidgets('is absent when deactivating', (tester) async {
      await open(tester);
      await tap(tester, _deactivate);
      expect(find.byKey(_keepName), findsNothing);
      await submit(tester);
      expect(api.requests.single.keepName, isNull);
    });

    testWidgets('has no chosen answer and must be answered', (tester) async {
      await open(tester);
      await tap(tester, _delete);
      expect(
          tester
              .widget<RadioGroup<bool>>(find.byType(RadioGroup<bool>))
              .groupValue,
          isNull);

      await submit(tester);
      expect(find.text('Choose an answer to continue.'), findsOneWidget);
      expect(api.requests, isEmpty);

      await tap(tester, _removeName);
      expect(find.text('Choose an answer to continue.'), findsNothing);
      await submit(tester);
      expect(api.requests.single.keepName, isFalse);
    });

    testWidgets('keeping the name changes what is erased and kept',
        (tester) async {
      const notes = "Teachers' notes about you";
      await open(tester);
      await tap(tester, _delete);
      expect(inList('closureErasedList', notes), findsOneWidget);
      expect(inList('closureKeptList', notes), findsNothing);

      await tap(tester, _keepName);
      expect(inList('closureErasedList', notes), findsNothing);
      expect(inList('closureKeptList', notes), findsOneWidget);
      expect(find.textContaining('with your name'), findsOneWidget);
      expect(find.textContaining('Your name, email'), findsNothing);

      await submit(tester);
      expect(api.requests.single.keepName, isTrue);
    });

    // T105 (OQ-077): a report the person made stays for staff, without them.
    testWidgets('says that reports the person made are kept without them',
        (tester) async {
      await open(tester);
      await tap(tester, _delete);
      expect(
          inList('closureKeptList',
              'Reports you made, without your name or note, so that staff can finish reviewing them'),
          findsOneWidget);
    });

    // T152 (SP-009): the choice says how to undo it after erasure. No
    // address is shown until the app email exists.
    for (final (isRtl, text) in [
      (
        false,
        'If you keep it, you can ask us to remove it later, even after your '
            'account is erased, by email or through the web deletion page.'
      ),
      (
        true,
        'إذا أبقيته، يمكنك أن تطلب منا إزالته لاحقًا، حتى بعد محو حسابك، '
            'بالبريد الإلكتروني أو من صفحة حذف الحساب على الويب.'
      ),
    ]) {
      testWidgets(
          'says how to remove a kept name later '
          '(${isRtl ? 'Arabic' : 'English'})', (tester) async {
        await open(tester, isRtl: isRtl);
        await tap(tester, _delete);

        final later = find.byKey(const Key('closureNameLater'));
        expect(later, findsOneWidget);
        expect(tester.widget<Text>(later).data, text);
        expect(find.textContaining('@'), findsNothing);
        expect(
          tester.getTopLeft(later).dy,
          greaterThan(tester.getTopLeft(find.byKey(_removeName)).dy),
        );
      });
    }
  });

  group('every screen fits a small phone with 200% text', () {
    for (final isRtl in [true, false]) {
      for (final brightness in Brightness.values) {
        testWidgets('${isRtl ? 'Arabic' : 'English'} ${brightness.name}',
            (tester) async {
          tester.view
            ..physicalSize = const Size(320, 640)
            ..devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          api.status = const AccountClosureStatus(
              isAvailable: true, isInLiveSession: true, askKeepName: true);
          // Overflow throws in the test framework.
          await open(tester,
              isRtl: isRtl, brightness: brightness, textScale: 2);
          expect(
              find.text(isRtl
                  ? 'إيقاف الحساب أو حذفه'
                  : 'Deactivate or delete account'),
              findsOneWidget);
          await tap(tester, _delete);
          await tap(tester, _keepName);
          await submit(tester, password: 'wrong');
          await submit(tester);
          expect(find.text(isRtl ? 'أُغلق حسابك' : 'Your account is closed'),
              findsOneWidget);
        });
      }
    }
  });
}
