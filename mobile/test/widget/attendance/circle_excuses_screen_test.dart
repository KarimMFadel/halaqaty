import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/circle_excuses_screen.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/excuse_review_screen.dart';

import '../../helpers/fake_excuse_server.dart';
import '../../helpers/stub_auth_notifier.dart';

const _list = CircleExcusesScreen(circleId: 'fajr', circleName: 'حلقة الفجر');
const _review = ExcuseReviewScreen(requestId: 'r1');

final _accept = find.byKey(const Key('excuseDecision-approved'));
final _refuse = find.byKey(const Key('excuseDecision-rejected'));
final _change = find.byKey(const Key('excuseChange'));
final _failure = find.byKey(const Key('excuseFailure'));

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _pump(WidgetTester tester, FakeExcuseServer server, Widget screen,
        {bool rtl = true, double textScale = 1, Size? size}) =>
    pumpExcuse(tester, server, screen,
        userId: 'teacher-1',
        rtl: rtl,
        textScale: textScale,
        size: size ?? const Size(390, 844));

Iterable<String> _said(WidgetTester tester) =>
    tester.takeAnnouncements().map((said) => said.message);

void main() {
  testWidgets('an open review stays when the user becomes known',
      (tester) async {
    final auth = StubAuthNotifier()..becomeAuthenticated('account-a');
    final server = FakeExcuseServer([excuseJson('r1')]);
    await pumpExcuse(tester, server, _review,
        overrides: [authControllerProvider.overrideWith((_) => auth)]);
    expect(_accept, findsOneWidget);
    final reads = server.calls.length;

    auth.learnUser(signedInAs('teacher-1').user!);
    await tester.pump();
    expect(_accept, findsOneWidget);
    await tester.pumpAndSettle();
    expect(server.calls, hasLength(reads));
  });

  group('list', () {
    testWidgets('filters by status and keeps closed requests apart',
        (tester) async {
      await _pump(
        tester,
        FakeExcuseServer([
          excuseJson('moved', studentName: 'مريم أحمد', isApplicable: false),
          excuseJson('open', studentName: 'يوسف علي'),
          excuseJson('done', studentName: 'خالد عمر', status: 'approved'),
        ]),
        _list,
      );
      expect(find.text('يوسف علي'), findsOneWidget);
      expect(find.text('خالد عمر'), findsNothing);
      expect(find.text('عندي امتحان في المدرسة.'), findsNothing,
          reason: 'the reason is private to the review screen');
      double top(String text) => tester.getTopLeft(find.text(text)).dy;
      expect(top('يوسف علي'), lessThan(top('طلبات مغلقة')));
      expect(top('طلبات مغلقة'), lessThan(top('مريم أحمد')));

      await _tap(tester, find.byKey(const Key('progressTab-approved')));
      expect(find.text('خالد عمر'), findsOneWidget);
      await _tap(tester, find.byKey(const Key('progressTab-rejected')));
      expect(find.text('لا توجد أعذار هنا'), findsOneWidget);
    });

    testWidgets('loads every page before it shows closed requests',
        (tester) async {
      final server = FakeExcuseServer([
        excuseJson('moved', studentName: 'Maryam', isApplicable: false),
        for (var i = 0; i < 12; i++) excuseJson('$i', studentName: 'Student $i')
      ])
        ..pageSize = 5;
      await _pump(tester, server, _list, rtl: false);
      await tester.scrollUntilVisible(find.text('Maryam'), 300,
          scrollable: find
              .descendant(
                  of: find.byKey(const Key('progressContent')),
                  matching: find.byType(Scrollable))
              .first);
      expect(server.calls.map((call) => call.queryParameters['cursor']),
          [null, '5', '10']);
      expect(find.text('Closed requests'), findsOneWidget);
    });

    testWidgets('a decision moves the request out of the open list',
        (tester) async {
      await _pump(tester, FakeExcuseServer([excuseJson('r1')]), _list);
      await _tap(tester, find.byKey(const Key('excuse-r1')));
      await _tap(tester, _accept);
      await _tap(tester, find.byKey(const Key('progressBack')));
      expect(find.text('لا توجد أعذار تنتظر المراجعة'), findsOneWidget);
    });

    testWidgets('someone who is no longer staff sees nothing', (tester) async {
      final server = FakeExcuseServer([excuseJson('r1')])..onCall = (_) => 403;
      await _pump(tester, server, _list);
      expect(find.text('هذه البيانات غير متاحة'), findsOneWidget);
      expect(find.text('أحمد محمد'), findsNothing);
    });

    testWidgets('an archived circle’s requests are read-only', (tester) async {
      await _pump(
        tester,
        FakeExcuseServer([excuseJson('r1')]),
        const CircleExcusesScreen(
            circleId: 'fajr', circleName: 'حلقة الفجر', isArchived: true),
      );
      expect(find.text('الحلقة مؤرشفة، فالأعذار للقراءة فقط.'), findsOneWidget);
      await _tap(tester, find.byKey(const Key('excuse-r1')));
      expect(find.text('عندي امتحان في المدرسة.'), findsOneWidget);
      expect(_accept, findsNothing);
    });
  });

  group('review', () {
    testWidgets('accepts, shows the effect, and can change the decision',
        (tester) async {
      final server = FakeExcuseServer([excuseJson('r1')]);
      await _pump(tester, server, _review);
      expect(tester.getSize(_accept), tester.getSize(_refuse));
      expect(tester.widget(_accept).runtimeType,
          tester.widget(_refuse).runtimeType);

      await _tap(tester, _accept);
      expect(server.callsWith('POST').single.data,
          {'decision': 'approved', 'expected_version': 1});
      expect(_said(tester), contains('تم تسجيل القرار'));
      expect(find.text('إذا غاب الطالب، سيُسجَّل غيابه بعذر.'), findsOneWidget);
      expect(_accept, findsNothing);

      await _tap(tester, _change);
      await _tap(tester, _refuse);
      expect(server.callsWith('POST').last.data,
          {'decision': 'rejected', 'expected_version': 2});
      expect(find.textContaining('سالم حسن'), findsNWidgets(2));
    });

    testWidgets('repeating the decision in effect announces nothing',
        (tester) async {
      await _pump(tester,
          FakeExcuseServer([excuseJson('r1', status: 'approved')]), _review);
      _said(tester);
      await _tap(tester, _change);
      await _tap(tester, _accept);
      expect(_said(tester), isNot(contains('تم تسجيل القرار')));
      expect(_change, findsOneWidget);
    });

    testWidgets('decides once when tapped twice', (tester) async {
      final server = FakeExcuseServer([excuseJson('r1')]);
      final answer = Completer<Object?>();
      server.onCall = (call) => call.method == 'POST' ? answer.future : null;
      await _pump(tester, server, _review);
      await tester.tap(_accept);
      await tester.tap(_refuse);
      await tester.pumpAndSettle();
      expect(server.callsWith('POST'), hasLength(1));

      answer.complete(null);
      await tester.pumpAndSettle();
      expect(_change, findsOneWidget);
    });

    testWidgets('another reviewer’s decision closes the choices being changed',
        (tester) async {
      final server = FakeExcuseServer([excuseJson('r1', status: 'approved')]);
      await _pump(tester, server, _review, rtl: false);
      await _tap(tester, _change);
      server.requests.single['version'] = 2;
      await _tap(tester, _refuse);
      expect(
          find.textContaining('changed since you opened it'), findsOneWidget);
      expect(_refuse, findsNothing);
      expect(_change, findsOneWidget);
    });

    testWidgets('opening a request that is already open loads it again',
        (tester) async {
      final server = FakeExcuseServer([excuseJson('r1')]);
      await _pump(tester, server, _review);
      server.requests.single
        ..['reason'] = 'سبب جديد'
        ..['version'] = 2;
      await openExcuse(tester, _review);
      expect(find.text('سبب جديد'), findsOneWidget);
      expect(find.text('عندي امتحان في المدرسة.'), findsNothing);
    });

    testWidgets('a stale version shows the newer request before deciding',
        (tester) async {
      final server = FakeExcuseServer([excuseJson('r1')]);
      await _pump(tester, server, _review, rtl: false);
      server.requests.single
        ..['reason'] = 'A newer reason'
        ..['version'] = 2;
      await _tap(tester, _accept);
      expect(
          find.textContaining('changed since you opened it'), findsOneWidget);
      expect(find.text('A newer reason'), findsOneWidget);

      await _tap(tester, _accept);
      expect(server.callsWith('POST').last.data,
          {'decision': 'approved', 'expected_version': 2});
      expect(_failure, findsNothing);
    });

    for (final (name, failure, message) in [
      ('offline', Exception('offline'), 'The decision is not confirmed.'),
      ('403', 403, 'You cannot record a decision on this request.'),
      ('409 with nothing new', 409, 'The circle may be archived.'),
      ('429', 429, 'Too many attempts.'),
      ('500', 500, 'Could not record the decision.'),
    ]) {
      testWidgets('explains $name and leaves the choice open', (tester) async {
        final server = FakeExcuseServer([excuseJson('r1')]);
        server.onCall = (call) => call.method != 'POST'
            ? null
            : failure is Exception
                ? throw failure
                : failure;
        await _pump(tester, server, _review, rtl: false);
        await _tap(tester, _accept);
        expect(find.textContaining(message), findsOneWidget);
        expect(tester.widget<OutlinedButton>(_accept).onPressed, isNotNull);
      });
    }

    testWidgets('lost access hides the reason', (tester) async {
      final server = FakeExcuseServer([excuseJson('r1')]);
      await _pump(tester, server, _review);
      server.onCall = (_) => 404;
      await _tap(tester, _accept);
      expect(find.text('عندي امتحان في المدرسة.'), findsNothing);
      expect(find.text('هذه البيانات غير متاحة'), findsOneWidget);
    });

    for (final (name, request, note) in [
      (
        'a closed request',
        excuseJson('r1', isApplicable: false),
        'أُلغيت الجلسة أو تغيّر موعدها، فلا حاجة إلى قرار.'
      ),
      (
        'their own request',
        excuseJson('r1', studentId: 'teacher-1'),
        'لا يمكنك مراجعة عذرك.'
      ),
    ]) {
      testWidgets('offers no decision on $name', (tester) async {
        await _pump(tester, FakeExcuseServer([request]), _review);
        expect(find.text(note), findsOneWidget);
        expect(_accept, findsNothing);
        expect(_change, findsNothing);
      });
    }

    for (final (reason, direction) in [
      ('عندي امتحان.', TextDirection.rtl),
      ('I have an exam.', TextDirection.ltr),
    ]) {
      testWidgets('"$reason" reads in its own direction', (tester) async {
        await _pump(tester,
            FakeExcuseServer([excuseJson('r1', reason: reason)]), _review);
        expect(tester.widget<Text>(find.text(reason)).textDirection, direction);
      });
    }

    testWidgets('says that an erased reason is gone', (tester) async {
      await _pump(
          tester, FakeExcuseServer([excuseJson('r1', reason: null)]), _review);
      expect(find.text('السبب لم يعد متاحًا'), findsOneWidget);
    });

    testWidgets('labels a late student with the usual word', (tester) async {
      await _pump(
          tester,
          FakeExcuseServer(
              [excuseJson('r1', status: 'rejected', attendance: 'late')]),
          _review);
      expect(find.text('الحضور المسجل: متأخر'), findsOneWidget);
    });
  });

  for (final rtl in [true, false]) {
    testWidgets(
        'an erased student and reviewer read as deleted users, rtl: $rtl',
        (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(
        tester,
        FakeExcuseServer([
          excuseJson('r1',
              studentId: null,
              studentName: null,
              status: 'approved',
              decisions: [decisionJson('approved', by: null)]),
        ]),
        _list,
        rtl: rtl,
        textScale: 2,
        size: const Size(320, 640),
      );
      final label = rtl ? 'مستخدم محذوف' : 'Deleted user';
      await _tap(tester, find.byKey(const Key('progressTab-approved')));
      expect(find.text(label), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(label)), findsOneWidget);

      await _tap(tester, find.byKey(const Key('excuse-r1')));
      expect(find.text(label), findsOneWidget, reason: 'the student card');
      expect(find.textContaining(label), findsNWidgets(2),
          reason: 'and the reviewer of the decision');
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });

    testWidgets('both screens fit 320dp at 200% text, rtl: $rtl',
        (tester) async {
      await _pump(
        tester,
        FakeExcuseServer([
          excuseJson('r1'),
          excuseJson('r2', isApplicable: false),
        ]),
        _list,
        rtl: rtl,
        textScale: 2,
        size: const Size(320, 640),
      );
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await _tap(tester, find.byKey(const Key('excuse-r1')));
      await tester.ensureVisible(_refuse);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    });
  }
}
