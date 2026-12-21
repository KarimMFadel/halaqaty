import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';

import '../../helpers/small_phone.dart';
import 'progress_test_app.dart';

const _surah = '/circles/fajr/progress/ahmad/surahs/2';
const _post = '$_surah/assessments';

Finder _choice(String outcome) => find.byKey(Key('assessment-$outcome'));
final _confirm = find.byKey(const Key('assessmentConfirm'));

/// Text inside the assessment card only.
Finder _inCard(String text) => find.descendant(
    of: find.byKey(const Key('assessmentCard')), matching: visibleText(text));

String _key(RequestOptions request) =>
    request.headers['Idempotency-Key'] as String;

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<FakeProgressServer> _openSurah(
  WidgetTester tester, {
  bool rtl = true,
  double textScale = 1,
  Size size = const Size(390, 844),
}) async {
  final server = FakeProgressServer()
    ..canAssess = true
    ..surahs = {2: surahJson(2, status: 'in_progress', covered: 100)};
  await pumpProgress(tester, server,
      location: '/circle', rtl: rtl, textScale: textScale, size: size);
  await _tap(tester, find.byKey(const Key('circleStudent-ahmad')));
  await _openSurahFromMap(tester);
  return server;
}

Future<void> _openSurahFromMap(WidgetTester tester) async {
  await _tap(tester, find.byKey(const Key('progressTab-map')));
  await scrollProgressTo(tester, find.byKey(const Key('surahTile-2')));
  await _tap(tester, find.byKey(const Key('surahTile-2')));
}

void main() {
  testWidgets('records a confirmed decision and leaves coverage alone',
      (tester) async {
    final server = await _openSurah(tester);
    final sizes = [
      for (final outcome in ['memorized', 'needsRevision', 'deferred'])
        tester.getSize(_choice(outcome)),
    ];
    expect(sizes.toSet(), hasLength(1), reason: 'equal visual weight');
    expect(sizes.first.height, greaterThanOrEqualTo(48));

    await _tap(tester, _choice('memorized'));
    expect(server.requestsTo(_post), isEmpty, reason: 'needs a confirmation');
    server
      ..surahs = {2: surahJson(2, status: 'memorized', covered: 100)}
      ..assessments = [assessmentJson()];
    await _tap(tester, _confirm);

    expect(server.requestsTo(_post).single.data, {'outcome': 'memorized'});
    expect(_inCard('تم تسجيل القرار: محفوظة'), findsOneWidget);
    expect(_inCard('المعلم: أحمد، 9 نوفمبر 2026'), findsOneWidget);
    expect(visibleText('100 من 286 آية، 35%'), findsOneWidget);
    expect(visibleText('لا توجد تقييمات بعد'), findsNothing);

    await _tap(tester, find.byKey(const Key('progressBack')));
    expect(visibleText('محفوظة، 35%'), findsOneWidget,
        reason: 'the map shows the new status');
  });

  testWidgets('a deferred decision leaves the status unchanged',
      (tester) async {
    final server = await _openSurah(tester);
    await _tap(tester, _choice('deferred'));
    server.assessments = [assessmentJson(outcome: 'deferred')];
    await _tap(tester, _confirm);

    expect(_inCard('تم تسجيل القرار: مؤجل'), findsOneWidget);
    expect(visibleText('قيد الحفظ'), findsOneWidget);
  });

  testWidgets('a lost connection keeps the decision and its key',
      (tester) async {
    final server = await _openSurah(tester);
    server.onRequest =
        (request) => request.path == _post ? throw Exception('offline') : null;
    await _tap(tester, _choice('needsRevision'));
    await _tap(tester, _confirm);
    expect(_inCard('تأكيد القرار: تحتاج مراجعة'), findsOneWidget);
    expect(_inCard('التقييم يحتاج إلى اتصال'), findsOneWidget);
    await tester.pump(const Duration(minutes: 1));
    expect(server.requestsTo(_post), hasLength(1), reason: 'never queued');

    // Reopening the same choice is still the same decision.
    await _tap(tester, find.byKey(const Key('assessmentCancel')));
    await _tap(tester, _choice('needsRevision'));
    server.onRequest = null;
    await _tap(tester, _confirm);
    expect(_inCard('تم تسجيل القرار'), findsOneWidget);
    expect(server.requestsTo(_post), hasLength(2));
    expect(server.requestsTo(_post).map(_key).toSet(), hasLength(1));

    await _tap(tester, find.byKey(const Key('assessmentAgain')));
    await _tap(tester, _choice('needsRevision'));
    await _tap(tester, _confirm);
    expect(server.requestsTo(_post).map(_key).toSet(), hasLength(2),
        reason: 'a new decision has a new key');
  });

  testWidgets('a decision still being sent survives leaving the screen',
      (tester) async {
    final server = await _openSurah(tester);
    final answer = Completer<Object?>();
    server.onRequest =
        (request) => request.path == _post ? answer.future : null;
    await _tap(tester, _choice('memorized'));
    await _tap(tester, _confirm);
    await _tap(tester, find.byKey(const Key('progressBack')));
    answer.completeError(Exception('offline'));
    await tester.pumpAndSettle();

    await _openSurahFromMap(tester);
    expect(_inCard('تأكيد القرار: محفوظة'), findsOneWidget);
    expect(_inCard('التقييم يحتاج إلى اتصال'), findsOneWidget);
    server.onRequest = null;
    await _tap(tester, _confirm);
    expect(server.requestsTo(_post).map(_key), hasLength(2));
    expect(server.requestsTo(_post).map(_key).toSet(), hasLength(1));

    await _tap(tester, find.byKey(const Key('progressBack')));
    await _openSurahFromMap(tester);
    expect(_choice('memorized'), findsOneWidget,
        reason: 'an answered decision is finished');
  });

  testWidgets('switching account drops an unfinished decision', (tester) async {
    final server = await _openSurah(tester);
    server.onRequest =
        (request) => request.path == _post ? throw Exception('offline') : null;
    await _tap(tester, _choice('memorized'));
    await _tap(tester, _confirm);
    await _tap(tester, find.byKey(const Key('progressBack')));
    final auth = ProviderScope.containerOf(
            tester.element(find.byKey(const Key('progressContent'))))
        .read(authControllerProvider.notifier) as ProgressTestAuth;
    auth.switchTo('account-b');
    await tester.pumpAndSettle();

    server.onRequest = null;
    await _openSurahFromMap(tester);
    expect(_confirm, findsNothing);
    await _tap(tester, _choice('memorized'));
    await _tap(tester, _confirm);
    expect(server.requestsTo(_post).map(_key).toSet(), hasLength(2));
  });

  testWidgets('returning to an earlier choice is a new decision',
      (tester) async {
    final server = await _openSurah(tester);
    server.onRequest =
        (request) => request.path == _post ? throw Exception('offline') : null;
    for (final outcome in ['memorized', 'needsRevision', 'memorized']) {
      await _tap(tester, _choice(outcome));
      await _tap(tester, _confirm);
      await _tap(tester, find.byKey(const Key('assessmentCancel')));
    }

    // The first may be saved, so its key would return that older record.
    expect(server.requestsTo(_post).map(_key).toSet(), hasLength(3));
  });

  testWidgets('suggests an assessment only when the server does',
      (tester) async {
    final server = await _openSurah(tester);
    expect(_inCard('يمكن التقييم عند أي نسبة تغطية'), findsOneWidget);

    await _tap(tester, find.byKey(const Key('progressBack')));
    server.isAssessmentSuggested = true;
    await _openSurahFromMap(tester);
    expect(_inCard('اقتراح: اكتملت التغطية'), findsOneWidget);
  });

  testWidgets('says when the map could not be refreshed after a decision',
      (tester) async {
    final server = await _openSurah(tester);
    server
      ..surahs = {2: surahJson(2, status: 'memorized', covered: 100)}
      ..onRequest = (request) =>
          request.path == '/circles/fajr/progress/ahmad' ? 500 : null;
    await _tap(tester, _choice('memorized'));
    await _tap(tester, _confirm);
    await _tap(tester, find.byKey(const Key('progressBack')));
    expect(visibleText('قيد الحفظ، 35%'), findsOneWidget);

    server.onRequest = null;
    await _tap(tester, find.byKey(const Key('progressRefresh')));
    expect(visibleText('محفوظة، 35%'), findsOneWidget);
    expect(find.byKey(const Key('progressRefresh')), findsNothing);
  });

  testWidgets('a refusal offers the choices again if assessing is allowed',
      (tester) async {
    final server = await _openSurah(tester);
    server.onRequest = (request) => request.path == _post ? 403 : null;
    await _tap(tester, _choice('memorized'));
    await _tap(tester, _confirm);
    expect(_inCard('لم يُسجّل: محفوظة'), findsOneWidget);

    await _tap(tester, find.byKey(const Key('assessmentAgain')));
    expect(_choice('memorized'), findsOneWidget);
  });

  testWidgets('a conflict refreshes the Surah and keeps the choice',
      (tester) async {
    final server = await _openSurah(tester);
    server.onRequest = (request) => request.path == _post ? 409 : null;
    await _tap(tester, _choice('memorized'));
    server.surahs = {2: surahJson(2, status: 'needs_recap', covered: 100)};
    await _tap(tester, _confirm);

    expect(server.requestsTo(_surah), hasLength(2));
    expect(visibleText('تحتاج مراجعة'), findsOneWidget);
    expect(_inCard('تأكيد القرار: محفوظة'), findsOneWidget);
    server.onRequest = null;
    await _tap(tester, _confirm);
    expect(server.requestsTo(_post).map(_key).toSet(), hasLength(2));
  });

  testWidgets('says when the Surah could not be refreshed after a decision',
      (tester) async {
    final server = await _openSurah(tester);
    server.onRequest = (request) => request.path == _post ? null : 500;
    await _tap(tester, _choice('memorized'));
    await _tap(tester, _confirm);
    expect(_inCard('تم تسجيل القرار'), findsOneWidget);

    server
      ..onRequest = null
      ..surahs = {2: surahJson(2, status: 'in_revision', covered: 100)};
    await _tap(tester, find.byKey(const Key('progressRefresh')));
    expect(visibleText('قيد المراجعة'), findsOneWidget);
    expect(find.byKey(const Key('progressRefresh')), findsNothing);
  });

  testWidgets('a teacher who lost the role is told and cannot retry',
      (tester) async {
    final server = await _openSurah(tester);
    server.onRequest = (request) => request.path == _post ? 403 : null;
    await _tap(tester, _choice('memorized'));
    server.canAssess = false;
    await _tap(tester, _confirm);

    expect(_inCard('لم يعد بإمكانك تسجيل هذا القرار'), findsOneWidget);
    expect(_inCard('محفوظة'), findsOneWidget, reason: 'the choice stays');
    expect(_confirm, findsNothing);
    expect(find.byKey(const Key('assessmentAgain')), findsNothing);
    expect(visibleText('للقراءة فقط'), findsNothing);
    expect(visibleText('100 من 286 آية'), findsOneWidget);
  });

  testWidgets('an ended teacher role shows its cutoff on every open screen',
      (tester) async {
    final server = await _openSurah(tester);
    server.onRequest = (request) => request.path == _post ? 403 : null;
    await _tap(tester, _choice('memorized'));
    server
      ..canAssess = false
      ..accessUntil = '2026-12-01T15:00:00Z';
    await _tap(tester, _confirm);

    // Surah detail, Student progress, then Circle progress.
    for (var open = 0; open < 3; open++) {
      await tester.drag(
          find.byKey(const Key('progressContent')), const Offset(0, 800));
      await tester.pumpAndSettle();
      expect(visibleText('السجلات حتى 1 ديسمبر 2026'), findsOneWidget);
      await _tap(tester, find.byKey(const Key('progressBack')));
    }
  });

  testWidgets('one decision sends one request', (tester) async {
    final server = await _openSurah(tester);
    final answer = Completer<Object?>();
    server.onRequest =
        (request) => request.path == _post ? answer.future : null;
    await _tap(tester, _choice('memorized'));
    await tester.ensureVisible(_confirm);
    await tester.pumpAndSettle();
    await tester.tap(_confirm);
    await tester.tap(_confirm);
    await tester.pump();
    expect(tester.widget<ButtonStyleButton>(_confirm).onPressed, isNull);
    answer.complete(assessmentJson());
    await tester.pumpAndSettle();

    expect(server.requestsTo(_post), hasLength(1));
  });

  for (final rtl in [true, false]) {
    testWidgets('fits 320dp at 200% text, rtl: $rtl', (tester) async {
      await useSmallPhone(tester);
      final server =
          await _openSurah(tester, rtl: rtl, textScale: 2, size: smallPhone);
      for (final outcome in ['memorized', 'needsRevision', 'deferred']) {
        await expectReachable(tester, _choice(outcome));
      }
      await tapReachable(tester, _choice('deferred'));
      await tapReachable(tester, _confirm);
      expect(server.requestsTo(_post), hasLength(1));
      await expectReachable(tester, find.byKey(const Key('assessmentAgain')));
    });
  }
}
