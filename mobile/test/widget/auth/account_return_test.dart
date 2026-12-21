import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/localized_dates.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/auth/presentation/account_return_screen.dart';

import '../../helpers/stub_auth_notifier.dart';

const _restore = Key('accountReturnRestore');
const _signOut = Key('accountReturnSignOut');
const _continue = Key('accountReturnContinue');

class _ReturnAuth extends StubAuthNotifier {
  _ReturnAuth(DateTime eraseAfter)
      : super(
            initialState: AuthState(
                status: AuthStatus.unauthenticated,
                accountReturn: AccountReturn(eraseAfter: eraseAfter)));

  final calls = <String>[];
  AccountReturnProblem? nextProblem;
  Completer<void>? restoring;

  AccountReturn get _back => state.accountReturn!;

  @override
  Future<void> restoreAccount() async {
    calls.add('restore');
    state = state.copyWith(
        accountReturn:
            AccountReturn(eraseAfter: _back.eraseAfter, isRestoring: true));
    await restoring?.future;
    state = state.copyWith(
        accountReturn: AccountReturn(
            eraseAfter: _back.eraseAfter,
            restored: nextProblem == null,
            problem: nextProblem));
  }

  @override
  Future<void> finishAccountReturn() async => calls.add('continue');

  @override
  Future<void> leaveAccountReturn() async => calls.add('signOut');
}

void main() {
  final eraseAfter = DateTime(2027, 1, 19, 9, 30);
  late _ReturnAuth auth;

  setUp(() => auth = _ReturnAuth(eraseAfter));

  Future<void> open(WidgetTester tester, {bool isRtl = true}) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [authControllerProvider.overrideWith((_) => auth)],
      child: MaterialApp(
        theme: halaqatyLightTheme(),
        builder: (context, child) => Directionality(
          textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
          child: child!,
        ),
        home: const AccountReturnScreen(),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Key key) async {
    await tester.ensureVisible(find.byKey(key));
    await tester.tap(find.byKey(key));
    await tester.pumpAndSettle();
  }

  testWidgets('shows the date, what comes back, and what does not',
      (tester) async {
    await open(tester);
    expect(find.text('حسابك مغلق'), findsOneWidget);
    final date = localizedFullDate(eraseAfter, true);
    final time = localizedTime(eraseAfter, true);
    expect(find.textContaining(date), findsOneWidget);
    expect(find.textContaining(time), findsOneWidget);
    expect(find.text('يعود إليك ملفك ورسائلك وإعداداتك وعضوياتك الباقية.'),
        findsOneWidget);
    expect(
        find.text(
            'لا تعود ملكية الحلقات التي نقلتها، ولا تنشط الحلقات التي أُرشفت.'),
        findsOneWidget);
    expect(find.text('استرجاع الحساب'), findsOneWidget);
    expect(find.text('تسجيل الخروج'), findsOneWidget);
  });

  testWidgets('has no Back while the choice is open', (tester) async {
    await open(tester);
    expect(find.byType(BackButton), findsNothing);
    final scope = tester.widget<PopScope>(find.byType(PopScope));
    expect(scope.canPop, isFalse);
  });

  testWidgets('restoring shows progress, then success until Continue',
      (tester) async {
    auth.restoring = Completer<void>();
    await open(tester);
    await tester.tap(find.byKey(_restore));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byKey(_restore)).onPressed, isNull);
    expect(
        tester.widget<OutlinedButton>(find.byKey(_signOut)).onPressed, isNull);

    auth.restoring!.complete();
    await tester.pumpAndSettle();
    expect(find.text('عاد حسابك، وأُلغي موعد المحو.'), findsOneWidget);
    expect(find.byKey(_signOut), findsNothing);
    expect(auth.calls, ['restore']);

    await tap(tester, _continue);
    expect(auth.calls, ['restore', 'continue']);
  });

  testWidgets('a refused restore explains it and keeps the date',
      (tester) async {
    auth.nextProblem = AccountReturnProblem.refused;
    await open(tester);
    await tap(tester, _restore);
    expect(
        find.text(
            'تعذر استرجاع الحساب. إذا مر الموعد فلا يمكن استرجاعه. وإلا فسجّل الدخول مرة أخرى.'),
        findsOneWidget);
    expect(
        find.textContaining(localizedTime(eraseAfter, true)), findsOneWidget);
    expect(find.byKey(_signOut), findsOneWidget);
  });

  testWidgets('offline and failed attempts can be tried again', (tester) async {
    auth.nextProblem = AccountReturnProblem.offline;
    await open(tester, isRtl: false);
    await tap(tester, _restore);
    expect(find.text('There is no internet connection.'), findsOneWidget);
    expect(
        find.textContaining(localizedTime(eraseAfter, false)), findsOneWidget);

    auth.nextProblem = AccountReturnProblem.tryAgain;
    await tap(tester, _restore);
    expect(find.text('We could not complete this. Nothing changed. Try again.'),
        findsOneWidget);
    expect(auth.calls, ['restore', 'restore']);
  });

  testWidgets('signing out does not restore', (tester) async {
    await open(tester);
    await tap(tester, _signOut);
    expect(auth.calls, ['signOut']);
  });
}
