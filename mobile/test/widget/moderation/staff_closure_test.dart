import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/support_contact.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/auth/presentation/account_return_screen.dart';

import '../../helpers/fake_moderation_server.dart' show tapInView;
import '../../helpers/halaqaty_test_app.dart';
import '../../helpers/small_phone.dart';
import '../../helpers/stub_auth_notifier.dart';

final _delete = find.byKey(const Key('staffClosureDelete'));
final _confirm = find.byKey(const Key('moderationConfirm'));

class _ClosedAuth extends StubAuthNotifier {
  _ClosedAuth(StaffClosure closure)
      : super(
            initialState: AuthState(
                status: AuthStatus.unauthenticated, staffClosure: closure));

  final calls = <String>[];
  AccountReturnProblem? nextProblem;

  @override
  Future<void> requestClosedAccountDeletion() async {
    calls.add('delete');
    state = state.copyWith(
        staffClosure: state.staffClosure!.withRequest(
            eraseAfter: nextProblem == null ? DateTime(2027, 1, 24, 9) : null,
            problem: nextProblem));
  }

  @override
  Future<void> leaveAccountReturn() async => calls.add('signOut');
}

void main() {
  _ClosedAuth closed() => _ClosedAuth(StaffClosure(
        reason: 'threats',
        explanation: 'تهديد لأحد الطلاب',
        closedAt: DateTime(2026, 12, 24, 9),
      ));

  Future<void> open(WidgetTester tester, _ClosedAuth auth,
      {bool rtl = true, TransitionBuilder? builder}) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [authControllerProvider.overrideWith((_) => auth)],
      child: HalaqatyTestApp(
        brightness: Brightness.light,
        builder: builder ??
            (_, child) => Directionality(
                textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
                child: child!),
        home: const AccountReturnScreen(),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('shows the reason, the date and how to object, not Restore',
      (tester) async {
    await open(tester, closed());
    for (final text in [
      'أغلق مسؤولو التطبيق هذا الحساب',
      'تهديد',
      'تهديد لأحد الطلاب',
      'تاريخ الإغلاق: 24 ديسمبر 2026',
      objectionText(rtl: true),
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.byKey(const Key('accountReturnRestore')), findsNothing);
  });

  testWidgets('deletion asks first, then shows the erasure date',
      (tester) async {
    final auth = closed();
    await open(tester, auth, rtl: false);
    await tapInView(tester, _delete);
    for (final fact in [
      'You cannot cancel this request while the account is closed.',
      'We keep an encoded fingerprint of your email for one year after the erasure, so that it cannot be used for a new account.',
    ]) {
      expect(find.text(fact), findsOneWidget);
    }
    await tapInView(tester, find.byKey(const Key('moderationCancel')));
    expect(auth.calls, isEmpty);

    await tapInView(tester, _delete);
    await tapInView(tester, _confirm);
    expect(auth.calls, ['delete']);
    expect(find.textContaining('January 24, 2027'), findsOneWidget);
    expect(_delete, findsNothing);
  });

  testWidgets('a failed deletion is explained and can be tried again',
      (tester) async {
    final auth = closed()..nextProblem = AccountReturnProblem.offline;
    await open(tester, auth);
    await tapInView(tester, _delete);
    await tapInView(tester, _confirm);
    expect(find.text('لا يوجد اتصال بالإنترنت.'), findsOneWidget);
    expect(_delete, findsOneWidget);
  });

  testWidgets('a sign-in that is too old leads back to sign-in first',
      (tester) async {
    final auth = closed()..nextProblem = AccountReturnProblem.refused;
    await open(tester, auth, rtl: false);
    await tapInView(tester, _delete);
    await tapInView(tester, _confirm);
    expect(
        find.text(
            'To protect your data, sign in again, then ask for its deletion.'),
        findsOneWidget);
    expect(_delete, findsNothing);
    await tapInView(tester, find.byKey(const Key('staffClosureSignInAgain')));
    expect(auth.calls, ['delete', 'signOut']);
  });

  testWidgets('a closure without a stored reason keeps the date and deletion',
      (tester) async {
    await open(
        tester, _ClosedAuth(StaffClosure(closedAt: DateTime(2026, 12, 24, 9))),
        rtl: false);
    expect(find.text('App staff closed this account'), findsOneWidget);
    expect(find.text('Closed on: December 24, 2026'), findsOneWidget);
    expect(find.text(objectionText(rtl: false)), findsOneWidget);
    expect(find.text('Something else'), findsNothing);
    expect(_delete, findsOneWidget);
  });

  testWidgets('a remembered email is refused without mentioning a closure',
      (tester) async {
    final auth = _ClosedAuth(const StaffClosure());
    await open(tester, auth, rtl: false);
    expect(find.text('This email is not available'), findsOneWidget);
    expect(find.text('This email cannot be used for a new account.'),
        findsOneWidget);
    expect(find.textContaining('closed'), findsNothing);
    expect(find.text(objectionText(rtl: false)), findsNothing);
    expect(_delete, findsNothing);
    await tapInView(tester, find.byKey(const Key('staffClosureSignOut')));
    expect(auth.calls, ['signOut']);
  });

  for (final direction in TextDirection.values) {
    testWidgets('fits 320dp at 200% text (${direction.name})', (tester) async {
      await useSmallPhone(tester);
      await open(tester, closed(), builder: largeText(direction));
      await tapReachable(tester, _delete);
      await tapReachable(tester, _confirm);
      await expectReachable(
          tester, find.byKey(const Key('staffClosureSignOut')));
    });
  }
}
