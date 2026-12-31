import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/student_excuse_screen.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';

import '../../helpers/fake_excuse_server.dart';
import '../../helpers/stub_auth_notifier.dart';

final _screen = StudentExcuseScreen.session(
  occurrence: (
    circleId: 'fajr',
    sessionId: 'session-1',
    scheduleId: null,
    originalLocalDate: null,
  ),
  session: (
    circleName: 'حلقة الفجر',
    startsAt: DateTime.utc(2026, 12, 24, 4),
  ),
);

final _reason = find.byKey(const Key('excuseReason'));
final _send = find.byKey(const Key('excuseSend'));
final _edit = find.byKey(const Key('excuseEdit'));

String _typed(WidgetTester tester) =>
    tester.widget<TextField>(_reason).controller!.text;

bool _canSend(WidgetTester tester) =>
    tester.widget<FilledButton>(_send).onPressed != null;

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _sendText(WidgetTester tester, String text) async {
  await tester.enterText(_reason, text);
  await tester.pump();
  await _tap(tester, _send);
}

void main() {
  testWidgets('sends a trimmed reason, says so, and shows it under review',
      (tester) async {
    final server = FakeExcuseServer();
    await pumpExcuse(tester, server, _screen);
    expect(find.text('حلقة الفجر'), findsOneWidget);
    expect(find.text('الخميس 24 ديسمبر 2026، 6:00\u00A0ص'), findsOneWidget);
    expect(_canSend(tester), isFalse);

    await _sendText(tester, '  عندي امتحان.\n');

    final call = server.callsWith('POST').single;
    expect(call.path, '/circles/fajr/excuse-requests');
    expect(call.data, {
      'target': {'session_id': 'session-1'},
      'reason': 'عندي امتحان.',
    });
    expect(tester.takeAnnouncements().map((said) => said.message),
        contains('تم إرسال العذر'));
    expect(_reason, findsNothing);
    expect(find.text('قيد المراجعة'), findsOneWidget);
    expect(find.text('عندي امتحان.'), findsOneWidget);
    expect(find.text('لا يتغير حضورك قبل القرار.'), findsOneWidget);
    expect(find.text('لا يقرأ السبب إلا أنت ومعلمو الحلقة ومشرفوها الحاليون.'),
        findsOneWidget);
  });

  testWidgets('finds the student\'s request once the user is known',
      (tester) async {
    final auth = StubAuthNotifier()..becomeAuthenticated('account-a');
    await pumpExcuse(tester, FakeExcuseServer([excuseJson('r1')]), _screen,
        overrides: [authControllerProvider.overrideWith((_) => auth)]);
    expect(find.text('عندي امتحان في المدرسة.'), findsNothing);

    auth.learnUser(signedInAs('student-1').user!);
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();

    expect(find.text('عندي امتحان في المدرسة.'), findsOneWidget);
    expect(_send, findsNothing);
  });

  testWidgets('names a recurring session by its schedule and date',
      (tester) async {
    final server = FakeExcuseServer();
    await pumpExcuse(
      tester,
      server,
      StudentExcuseScreen.session(
        occurrence: (
          circleId: 'fajr',
          sessionId: null,
          scheduleId: 'schedule-1',
          originalLocalDate: '2026-12-24',
        ),
        session: (circleName: 'حلقة الفجر', startsAt: DateTime.utc(2026)),
      ),
    );
    await _sendText(tester, 'سفر');

    const target = {
      'schedule_id': 'schedule-1',
      'original_local_date': '2026-12-24',
    };
    expect(server.callsWith('GET').single.queryParameters, target);
    expect((server.callsWith('POST').single.data as Map)['target'], target);
  });

  testWidgets('refuses an invisible or long reason and counts code points',
      (tester) async {
    await pumpExcuse(tester, FakeExcuseServer(), _screen, rtl: false);
    await tester.enterText(_reason, '\u200B\u200F \u2060');
    await tester.pump();
    expect(_canSend(tester), isFalse);
    expect(find.text('Write a visible reason. Spaces alone are not enough.'),
        findsOneWidget);

    await tester.enterText(_reason, '👨\u200D👩\u200D👧');
    await tester.pump();
    expect(find.text('5 / 500'), findsOneWidget);
    expect(_canSend(tester), isTrue);

    await tester.enterText(_reason, 'a' * 501);
    await tester.pump();
    expect(find.text('501 / 500'), findsOneWidget);
    expect(
        find.text('The reason is longer than 500 characters.'), findsOneWidget);
    expect(_canSend(tester), isFalse);
  });

  for (final (name, failure, message) in [
    ('offline', Exception('offline'), 'Sending is not confirmed.'),
    ('403', 403, 'You cannot send an excuse in this circle now.'),
    ('404', 404, 'This session no longer accepts an excuse.'),
    ('409 without a request', 409, 'can no longer be sent or edited.'),
    ('422', 422, 'The text was not accepted.'),
    ('429', 429, 'Too many attempts.'),
    ('500', 500, 'Could not send.'),
  ]) {
    testWidgets('keeps the text after $name and can send it again',
        (tester) async {
      final server = FakeExcuseServer();
      server.onCall = (call) => call.method != 'POST'
          ? null
          : failure is Exception
              ? throw failure
              : failure;
      await pumpExcuse(tester, server, _screen, rtl: false);
      await _sendText(tester, 'I am ill');
      expect(find.textContaining(message), findsOneWidget);
      expect(_typed(tester), 'I am ill');

      server.onCall = null;
      await _tap(tester, _send);
      expect(find.text('Under review'), findsOneWidget);
      expect(find.text('I am ill'), findsOneWidget);
    });
  }

  testWidgets('a lost answer that was saved counts as sent on the next tap',
      (tester) async {
    final server = FakeExcuseServer([
      excuseJson('r1', status: 'rejected', version: 2),
    ]);
    await pumpExcuse(tester, server, _screen, rtl: false);
    await _tap(tester, _edit);
    expect(_typed(tester), isEmpty, reason: 'a new explanation starts empty');
    server.onCall = (call) {
      if (call.method != 'PATCH') return null;
      server.answer(call);
      throw Exception('the answer was lost');
    };
    await _sendText(tester, 'A doctor’s note');
    expect(find.textContaining('not confirmed'), findsOneWidget);

    server.onCall = null;
    await _tap(tester, _send);
    expect(server.callsWith('PATCH').last.data,
        {'reason': 'A doctor’s note', 'expected_version': 2});
    expect(find.text('Under review'), findsOneWidget);
    expect(find.byKey(const Key('excuseFailure')), findsNothing);
  });

  testWidgets('another device’s request turns the form into an edit',
      (tester) async {
    final server = FakeExcuseServer();
    await pumpExcuse(tester, server, _screen, rtl: false);
    server.requests.add(excuseJson('r1', reason: 'First', version: 1));
    server.onCall = (call) => call.method == 'POST' ? 409 : null;
    await _sendText(tester, 'Second');
    expect(find.textContaining('changed since you opened it'), findsOneWidget);
    expect(_typed(tester), 'Second');

    await _tap(tester, find.text('Save changes'));
    expect(server.callsWith('PATCH').single.data,
        {'reason': 'Second', 'expected_version': 1});
    expect(find.text('Second'), findsOneWidget);
  });

  testWidgets('an accepted request cannot be edited, even after a late save',
      (tester) async {
    final server = FakeExcuseServer([excuseJson('r1')]);
    await pumpExcuse(tester, server, _screen);
    await _tap(tester, _edit);
    expect(_typed(tester), 'عندي امتحان في المدرسة.');
    server.requests.single
      ..['status'] = 'approved'
      ..['version'] = 2
      ..['decisions'] = [decisionJson('approved')];
    await _sendText(tester, 'سبب آخر');

    expect(find.textContaining('تغيّر هذا الطلب'), findsOneWidget);
    expect(_reason, findsNothing);
    expect(_edit, findsNothing);
    expect(
        find.text('إذا غبت عن الجلسة، سيُسجَّل غيابك بعذر.'), findsOneWidget);
  });

  testWidgets('shows each decision with who made it and when', (tester) async {
    await pumpExcuse(
      tester,
      FakeExcuseServer([
        excuseJson('r1', status: 'rejected', version: 3, decisions: [
          decisionJson('rejected'),
          decisionJson('approved', by: 'منى علي'),
        ]),
      ]),
      const StudentExcuseScreen.request('r1'),
    );
    expect(find.text('غير مقبول'), findsNWidgets(2));
    expect(find.text('مقبول'), findsOneWidget);
    expect(find.textContaining('سالم حسن'), findsOneWidget);
    expect(find.textContaining('منى علي'), findsOneWidget);
    expect(find.textContaining('الأحد 20 ديسمبر 2026، 5:10\u00A0م'),
        findsNWidgets(2));
    expect(
        find.text('أُرسل: السبت 19 ديسمبر 2026، 8:15\u00A0م'), findsOneWidget);
    expect(find.text('إرسال توضيح جديد'), findsOneWidget);
  });

  testWidgets('a closed request says why and offers no edit', (tester) async {
    await pumpExcuse(
        tester,
        FakeExcuseServer([excuseJson('r1', isApplicable: false)]),
        const StudentExcuseScreen.request('r1'));
    expect(find.text('طلب مغلق'), findsOneWidget);
    expect(find.text('أُلغيت الجلسة أو تغيّر موعدها، فلم يعد الطلب مطلوبًا.'),
        findsOneWidget);
    expect(_edit, findsNothing);
  });

  for (final (status, effect) in [
    ('present', 'حضرت الجلسة، فبقي حضورك كما هو.'),
    ('late', 'حضرت الجلسة، فبقي حضورك كما هو.'),
    ('excused', 'سُجّل غيابك بعذر.'),
    ('absent', 'الحضور المسجل: غائب'),
  ]) {
    testWidgets('an accepted excuse explains a $status record', (tester) async {
      await pumpExcuse(
          tester,
          FakeExcuseServer(
              [excuseJson('r1', status: 'approved', attendance: status)]),
          const StudentExcuseScreen.request('r1'));
      expect(find.text(effect), findsOneWidget);
    });
  }

  testWidgets('a request that is not theirs is unavailable', (tester) async {
    await pumpExcuse(tester, FakeExcuseServer(),
        const StudentExcuseScreen.request('missing'));
    expect(find.text('هذه البيانات غير متاحة'), findsOneWidget);
  });

  testWidgets('never shows another student’s request to a former student',
      (tester) async {
    await pumpExcuse(
        tester,
        FakeExcuseServer([excuseJson('r1', studentId: 'someone-else')]),
        _screen);
    expect(find.text('عندي امتحان في المدرسة.'), findsNothing);
    expect(_reason, findsOneWidget);
  });

  testWidgets('sends once when tapped twice', (tester) async {
    final server = FakeExcuseServer();
    final answer = Completer<Object?>();
    server.onCall = (call) => call.method == 'POST' ? answer.future : null;
    await pumpExcuse(tester, server, _screen);
    await tester.enterText(_reason, 'مرض');
    await tester.pump();
    await tester.tap(_send);
    await tester.tap(_send);
    await tester.pumpAndSettle();
    expect(server.callsWith('POST'), hasLength(1));

    answer.complete(null);
    await tester.pumpAndSettle();
    expect(find.text('قيد المراجعة'), findsOneWidget);
  });

  testWidgets('a failed send is read out', (tester) async {
    final semantics = tester.ensureSemantics();
    final server = FakeExcuseServer()
      ..onCall = (call) => call.method == 'POST' ? 500 : null;
    await pumpExcuse(tester, server, _screen);
    await _sendText(tester, 'مرض');
    expect(tester.getSemantics(find.byKey(const Key('excuseFailure'))),
        isSemantics(isLiveRegion: true));
    semantics.dispose();
  });

  testWidgets('opening a request that is already open loads it again',
      (tester) async {
    final server = FakeExcuseServer([excuseJson('r1')]);
    const screen = StudentExcuseScreen.request('r1');
    await pumpExcuse(tester, server, screen);
    server.requests.single
      ..['status'] = 'approved'
      ..['version'] = 2;
    await openExcuse(tester, screen);
    expect(find.text('مقبول'), findsOneWidget);
    expect(find.text('قيد المراجعة'), findsNothing);
    expect(server.calls, hasLength(2));
  });

  testWidgets('says when an open request could not be loaded again',
      (tester) async {
    final server = FakeExcuseServer([excuseJson('r1')]);
    const screen = StudentExcuseScreen.request('r1');
    await pumpExcuse(tester, server, screen);
    server.onCall = (_) => throw Exception('offline');
    await openExcuse(tester, screen);
    expect(find.text('تعذر تحديث العذر.'), findsOneWidget);
    expect(find.text('قيد المراجعة'), findsOneWidget);

    server.onCall = null;
    await _tap(tester, find.text('إعادة المحاولة'));
    expect(find.text('تعذر تحديث العذر.'), findsNothing);
  });

  testWidgets('too many requests on loading asks to wait', (tester) async {
    await pumpExcuse(tester, FakeExcuseServer()..onCall = (_) => 429, _screen);
    expect(find.text('محاولات كثيرة. انتظر دقيقة ثم حاول مرة أخرى.'),
        findsOneWidget);
    expect(find.byKey(const Key('progressRetry')), findsOneWidget);
  });

  testWidgets('loading offline offers a retry', (tester) async {
    final server = FakeExcuseServer([excuseJson('r1')])
      ..onCall = (_) => throw Exception('offline');
    await pumpExcuse(tester, server, _screen);
    expect(find.text('لا يوجد اتصال'), findsOneWidget);
    server.onCall = null;
    await _tap(tester, find.byKey(const Key('progressRetry')));
    expect(find.text('قيد المراجعة'), findsOneWidget);
  });

  // Found on an Android 9 phone with a 360 x 640 screen: the keyboard hid
  // Send, so the student had to scroll to reach it.
  for (final rtl in [true, false]) {
    testWidgets('Send stays above the keyboard on a small phone, rtl: $rtl',
        (tester) async {
      await pumpExcuse(tester, FakeExcuseServer(), _screen,
          rtl: rtl, size: const Size(360, 640));
      await tester.tap(_reason);
      await tester.pump();
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      await tester.enterText(_reason, 'عندي امتحان');
      await tester.pumpAndSettle();

      final visibleBottom = 640.0 - 300;
      expect(tester.getRect(_send).bottom, lessThanOrEqualTo(visibleBottom));
      expect(tester.getRect(_send).top, greaterThan(0));
      expect(
          tester
              .hitTestOnBinding(tester.getCenter(_send))
              .path
              .any((entry) => entry.target == tester.renderObject(_send)),
          isTrue);
    });
  }

  testWidgets('the keyboard does not learn the reason', (tester) async {
    await pumpExcuse(tester, FakeExcuseServer(), _screen);
    expect(tester.widget<TextField>(_reason).enableIMEPersonalizedLearning,
        isFalse);
  });

  for (final rtl in [true, false]) {
    testWidgets('fits 320dp at 200% text, rtl: $rtl', (tester) async {
      final server = FakeExcuseServer([
        excuseJson('r1',
            status: 'rejected', decisions: [decisionJson('rejected')]),
      ]);
      await pumpExcuse(tester, server, _screen,
          rtl: rtl, textScale: 2, size: const Size(320, 640));
      await _tap(tester, _edit);
      await tester.enterText(_reason, 'a' * 501);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    });
  }
}
