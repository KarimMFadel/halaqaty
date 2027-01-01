import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/features/progress/application/next_assignment_providers.dart';
import 'package:halaqaty_mobile/features/progress/presentation/next_assignment_editor.dart';
import 'package:halaqaty_mobile/features/progress/presentation/student_frame.dart';
import 'package:halaqaty_mobile/features/progress/presentation/student_progress_screen.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room/next_assignment_step.dart';

import '../../../helpers/assignment_room.dart';
import '../../../helpers/fake_session_room.dart';
import '../../../helpers/floating_menu.dart';
import '../../../helpers/small_phone.dart';
import '../../progress/progress_test_app.dart';

const RecitationRange _whole =
    (surahId: 67, fromAyah: 1, toSurahId: 67, toAyah: 15);
const RecitationRange _rest =
    (surahId: 67, fromAyah: 11, toSurahId: 67, toAyah: 15);

final _step = find.byType(NextAssignmentStep);
final _save = find.byKey(const Key('assignmentSave'));
final _notNow = find.byKey(const Key('assignmentNotNow'));
final _due = find.byKey(const Key('queueDueAssignment'));
final _next = find.byKey(const Key('queueNextStep'));

final _mulk = partJson('new_memorization', rangeJson(67, 1, 15));
final _mulkRest = partJson('new_memorization', rangeJson(67, 1, 15),
    rest: rangeJson(67, 11, 15));
final _nuh = partJson('revision', rangeJson(71, 1, 28));
final _nuhRest =
    partJson('revision', rangeJson(71, 1, 28), rest: rangeJson(71, 20, 28));

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

/// Finishes the current recitation and saves it as shown.
Future<void> _grade(WidgetTester tester, {bool rtl = true}) async {
  await _tap(tester, _next);
  await _tap(tester, find.text(rtl ? 'جيد' : 'Good'));
  await _tap(tester, find.text(rtl ? 'حفظ التقييم' : 'Save grade'));
}

bool _isEnabled(WidgetTester tester, Finder button) =>
    tester.widget<ButtonStyleButton>(button).onPressed != null;

void main() {
  group('the turn starts from the assignment', () {
    testWidgets('and records it without a change', (tester) async {
      final room = AssignmentRoom()
        ..server.assignments = {
          'ahmad': [_mulk, _nuh]
        };
      await room.pump(tester);
      expect(find.descendant(of: _due, matching: visibleText('الملك 1–15')),
          findsOneWidget);
      expect(find.descendant(of: _due, matching: visibleText('نوح')),
          findsNothing);

      await _tap(tester, _next);
      expect(visibleText('المقروء: الملك 1–15'), findsOneWidget);
      await _tap(tester, find.text('جيد'));
      await _tap(tester, find.text('حفظ التقييم'));
      expect(room.queueApi.completions.single.recited, _whole);
    });

    testWidgets('the rest after an earlier "Not now"', (tester) async {
      final room = AssignmentRoom()
        ..server.assignments = {
          'ahmad': [_mulkRest]
        };
      await room.pump(tester);
      expect(visibleText('الملك 11–15'), findsOneWidget);
      await _grade(tester);
      expect(room.queueApi.completions.single.recited, _rest);
    });

    for (final (reason, start, isKnown) in [
      ('set after the session started', DateTime.utc(2026, 12, 16, 17), true),
      ('in a session whose start is unknown', null, false),
    ]) {
      testWidgets('but not one $reason', (tester) async {
        final room = AssignmentRoom(startedAt: start, isStartKnown: isKnown)
          ..server.assignments = {
            'ahmad': [_mulk]
          };
        await room.pump(tester);
        expect(_due, findsNothing);
        await _grade(tester);
        expect(room.queueApi.completions.single.recited, isNull);
      });
    }

    testWidgets('a failed load uses the round, says so, and can be retried',
        (tester) async {
      var isOffline = true;
      final room = AssignmentRoom()
        ..server.assignments = {
          'ahmad': [_mulk]
        };
      room.server.onRequest = (_) => isOffline ? 500 : null;
      await room.pump(tester);
      expect(_due, findsNothing);
      expect(visibleText('تعذر تحميل واجب الطالب'), findsOneWidget);
      await _tap(tester, _next);
      expect(visibleText('المقروء: الملك 1–30'), findsOneWidget);

      isOffline = false;
      await _tap(tester, find.byKey(const Key('queueRetryAssignments')));
      expect(visibleText('المقروء: الملك 1–15'), findsOneWidget);
      expect(visibleText('تعذر تحميل واجب الطالب'), findsNothing);
    });

    testWidgets('a later failure never leaves an old assignment in use',
        (tester) async {
      final room = AssignmentRoom()
        ..server.assignments = {
          'ahmad': [_mulk]
        };
      await room.pump(tester);
      await _grade(tester);
      await _tap(tester, _notNow);
      room.server.onRequest = (_) => 500;
      room.queueApi
        ..nextRound()
        ..selected = 'ahmad';
      await room.changeTurn(tester);
      expect(_due, findsNothing);
      expect(visibleText('تعذر تحميل واجب الطالب'), findsOneWidget);
    });

    testWidgets('it is read again for each turn', (tester) async {
      final room = AssignmentRoom()
        ..server.assignments = {'ahmad': [], 'maryam': []};
      await room.pump(tester);
      final opened = room.reads;
      // Another member of staff changed it meanwhile.
      room.server.assignments = {
        'ahmad': [],
        'maryam': [_mulk]
      };
      room.queueApi.statuses['ahmad'] = 'skipped';
      room.queueApi.selected = 'maryam';
      await room.changeTurn(tester);
      expect(room.reads, opened + 1);
      expect(find.text('واجب مريم علي: حفظ جديد'), findsOneWidget);
    });

    testWidgets('a short load does not move the order', (tester) async {
      final room = AssignmentRoom()
        ..server.assignments = {'ahmad': [], 'maryam': []};
      await room.pump(tester);
      final order = tester.getTopLeft(find.text('ترتيب التلاوة'));
      final answer = Completer<Object?>();
      room.server.onRequest = (_) => answer.future;
      room.queueApi.statuses['ahmad'] = 'skipped';
      room.queueApi.selected = 'maryam';
      await room.queue.connect(roomSessionId, listenRealtime: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(visibleText('جارٍ تحميل واجب الطالب'), findsNothing);
      expect(tester.getTopLeft(find.text('ترتيب التلاوة')), order);

      await tester.pump(const Duration(milliseconds: 100));
      final loading = visibleText('جارٍ تحميل واجب الطالب');
      expect(loading, findsOneWidget);
      expect(tester.getSemantics(loading).flagsCollection.isLiveRegion, isTrue);
      answer.complete(null);
      await tester.pumpAndSettle();
      expect(visibleText('جارٍ تحميل واجب الطالب'), findsNothing);
    });

    testWidgets('without grades, the range is confirmed first', (tester) async {
      final room = AssignmentRoom(gradingRequired: false)
        ..server.assignments = {
          'ahmad': [_mulk]
        };
      await room.pump(tester);
      await _tap(tester, _next);
      expect(room.queueApi.completions, isEmpty);
      expect(find.text('ممتاز'), findsNothing);
      await tester.pump(const Duration(milliseconds: 500));
      await _tap(tester, visibleText('تأكيد: الملك 1–15'));
      expect(room.queueApi.completions.single,
          (entryId: 'ahmad', grade: null, recited: _whole));
      expect(visibleText('سُجلت تلاوة يوسف أحمد'), findsOneWidget);
    });

    for (final (outcome, students, label, recited) in [
      (
        'its part arrives',
        {
          'ahmad': [_mulk]
        },
        'تأكيد: الملك 1–15',
        _whole
      ),
      ('there is no part', {'ahmad': <Json>[]}, 'تأكيد: الملك 1–30', null),
    ]) {
      testWidgets('without grades, finishing while loading asks; then $outcome',
          (tester) async {
        final room = AssignmentRoom(gradingRequired: false)
          ..server.assignments = students;
        final answer = Completer<Object?>();
        room.server.onRequest = (_) => answer.future;
        await room.pump(tester);
        await tester.pump(const Duration(milliseconds: 300));
        expect(visibleText('جارٍ تحميل واجب الطالب'), findsOneWidget);
        await _tap(tester, _next);
        expect(room.queueApi.completions, isEmpty);
        await tester.pump(const Duration(milliseconds: 300));
        expect(visibleText('جارٍ تحميل واجب الطالب'), findsOneWidget);
        expect(visibleText('تأكيد: الملك 1–30'), findsOneWidget);

        answer.complete(null);
        await tester.pumpAndSettle();
        expect(visibleText('جارٍ تحميل واجب الطالب'), findsNothing);
        await tester.pump(const Duration(milliseconds: 500));
        await _tap(tester, visibleText(label));
        expect(room.queueApi.completions.single,
            (entryId: 'ahmad', grade: null, recited: recited));
      });
    }

    testWidgets('a test round never waits for assignments', (tester) async {
      final room = AssignmentRoom(gradingRequired: false, roundType: 'test');
      final answer = Completer<Object?>();
      room.server.onRequest = (_) => answer.future;
      await room.pump(tester);
      await tester.pump(const Duration(milliseconds: 300));
      expect(visibleText('جارٍ تحميل واجب الطالب'), findsNothing);
      await tester.tap(_next);
      await tester.pump();
      expect(room.queueApi.completions, hasLength(1));
      answer.complete(null);
      await tester.pumpAndSettle();
    });

    testWidgets('a graded round says it is loading and still finishes',
        (tester) async {
      final room = AssignmentRoom();
      final answer = Completer<Object?>();
      room.server.onRequest = (_) => answer.future;
      await room.pump(tester);
      await tester.pump(const Duration(milliseconds: 300));
      expect(visibleText('جارٍ تحميل واجب الطالب'), findsOneWidget);
      await _tap(tester, _next);
      await _tap(tester, find.text('جيد'));
      await tester.tap(find.text('حفظ التقييم'));
      await tester.pump();
      expect(room.queueApi.completions, hasLength(1));
      answer.complete(null);
      await tester.pumpAndSettle();
    });

    testWidgets('a double tap on Finish does not confirm the range',
        (tester) async {
      final room = AssignmentRoom(gradingRequired: false)
        ..server.assignments = {
          'ahmad': [_mulk]
        };
      await room.pump(tester);
      final place = tester.getCenter(_next);
      await tester.tapAt(place);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tapAt(place);
      await tester.pump();
      expect(room.queueApi.completions, isEmpty);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tapAt(place);
      await tester.pumpAndSettle();
      expect(room.queueApi.completions, hasLength(1));
    });

    testWidgets('a far revision round starts from far revision',
        (tester) async {
      final room = AssignmentRoom(roundType: 'old_revision')
        ..server.assignments = {
          'ahmad': [_mulk, partJson('old_revision', rangeJson(71, 1, 28))]
        };
      await room.pump(tester);
      expect(find.text('واجب يوسف أحمد: مراجعة بعيدة'), findsOneWidget);
      expect(find.descendant(of: _due, matching: visibleText('نوح 1–28')),
          findsOneWidget);
    });

    testWidgets('without grades or an assignment, the turn ends at once',
        (tester) async {
      final room = AssignmentRoom(gradingRequired: false);
      await room.pump(tester);
      await _tap(tester, _next);
      expect(room.queueApi.completions.single,
          (entryId: 'ahmad', grade: null, recited: null));
      expect(_step, findsOneWidget);
    });

    testWidgets('a student sees only their own, and asks only for it',
        (tester) async {
      final room = AssignmentRoom(isStaff: false);
      room.server
        ..assignments = {
          'maryam': [_mulk]
        }
        ..myAssignments = [
          {
            'circle_id': 'rahma',
            'circle_name': 'حلقة الرحمة',
            'parts': [partJson('new_memorization', rangeJson(2, 1, 5))],
          },
          {
            'circle_id': 'fajr',
            'circle_name': 'حلقة الفجر',
            'parts': [_mulkRest],
          },
        ];
      await room.pump(tester);
      expect(visibleText('واجبك: الملك 11–15'), findsOneWidget);
      expect(visibleText('البقرة'), findsNothing);
      expect(room.reads, 0);
    });

    testWidgets('a student does not see one set during the session',
        (tester) async {
      final room = AssignmentRoom(
          isStaff: false, startedAt: DateTime.utc(2026, 12, 16, 17));
      room.server.myAssignments = [
        {
          'circle_id': 'fajr',
          'circle_name': 'حلقة الفجر',
          'parts': [_mulk],
        },
      ];
      await room.pump(tester);
      expect(visibleText('واجبك:'), findsNothing);
    });
  });

  group('the step after a turn', () {
    /// Opens the step for `ahmad`, who then has [after].
    Future<AssignmentRoom> openStep(
      WidgetTester tester, {
      required List<Json> before,
      required List<Json> after,
      bool rtl = true,
      double textScale = 1,
      Size size = const Size(390, 844),
    }) async {
      final room = AssignmentRoom()..server.assignments = {'ahmad': before};
      room.queueApi.onCompleted =
          () => room.server.assignments = {'ahmad': after};
      if (!rtl) room.queueApi.names['ahmad'] = 'Yusuf';
      await room.pump(tester, rtl: rtl, textScale: textScale, size: size);
      await _grade(tester, rtl: rtl);
      return room;
    }

    testWidgets('one tap saves the rest of the part just recited',
        (tester) async {
      final room = await openStep(tester,
          before: [_mulk, _nuhRest], after: [_mulkRest, _nuhRest]);
      expect(visibleText('حُفظ تقييم يوسف أحمد: جيد'), findsOneWidget);
      expect(visibleText('واجب يوسف أحمد للمرة القادمة'), findsOneWidget);
      expect(visibleText('ويبدأ من الجلسة القادمة'), findsOneWidget);
      expect(visibleText('الملك 11–15'), findsOneWidget);
      expect(find.text('الباقي'), findsOneWidget);
      expect(
          find.byKey(const Key('assignmentRest-nearRevision')), findsOneWidget,
          reason: 'the rest of another part is only suggested');

      await _tap(tester, _save);
      expect(room.saved, [
        {'new_memorization': rangeJson(67, 11, 15)},
      ]);
      expect(_step, findsNothing);
      expect(find.text('حُفظ الواجب'), findsOneWidget);
      // Nothing covers the next step, and the message goes with it.
      await _tap(tester, find.text('التالي: مريم علي'));
      expect(room.queueApi.selected, 'maryam');
      expect(find.text('حُفظ الواجب'), findsNothing);
    });

    testWidgets('"Not now" changes nothing, and the next student can be called',
        (tester) async {
      final room = await openStep(tester, before: [_mulk], after: [_mulkRest]);
      await _tap(tester, _notNow);
      expect(room.saved, isEmpty);
      expect(_step, findsNothing);
      await _tap(tester, find.text('التالي: مريم علي'));
      expect(room.queueApi.selected, 'maryam');
    });

    testWidgets('"Not now" drops the choices, and the rest is offered later',
        (tester) async {
      final room = await openStep(tester, before: [_mulk], after: [_mulkRest]);
      final container = ProviderScope.containerOf(tester.element(_step));
      final draft =
          nextAssignmentProvider((circleId: 'fajr', studentId: 'ahmad'));
      // The student's page, open in another tab, keeps the draft alive.
      final page = container.listen(draft, (_, __) {});
      addTearDown(page.close);
      expect(container.read(draft).changes, isNotEmpty);
      await _tap(tester, _notNow);
      expect(container.read(draft).changes, isEmpty);
      expect(room.saved, isEmpty);
    });

    testWidgets('leaves out what was left unsaved on the student\'s page',
        (tester) async {
      final room = AssignmentRoom()
        ..server.assignments = {
          'ahmad': [_mulk, _nuh]
        };
      room.queueApi.onCompleted = () => room.server.assignments = {
            'ahmad': [_mulkRest, _nuh]
          };
      await room.pump(tester,
          otherTab: const StudentProgressScreen(
              student: StaffStudent(
                  circleId: 'fajr',
                  circleName: 'حلقة الفجر',
                  id: 'ahmad',
                  name: 'يوسف أحمد')));
      room.isOtherTab.value = true;
      await tester.pumpAndSettle();
      await _tap(tester, find.byKey(const Key('assignmentClear-nearRevision')));
      room.isOtherTab.value = false;
      await tester.pumpAndSettle();

      await _grade(tester);
      expect(visibleText('نوح 1–28'), findsOneWidget);
      await _tap(tester, _save);
      expect(room.saved, [
        {'new_memorization': rangeJson(67, 11, 15)},
      ]);
    });

    for (final isSavedFirst in [true, false]) {
      testWidgets(
          'a save on its way from the student\'s page neither blocks nor closes '
          'it, ending before the parts arrive: $isSavedFirst', (tester) async {
        final room = AssignmentRoom()
          ..server.assignments = {
            'ahmad': [_mulk, _nuh]
          };
        await room.pump(tester,
            otherTab: const StudentProgressScreen(
                student: StaffStudent(
                    circleId: 'fajr',
                    circleName: 'حلقة الفجر',
                    id: 'ahmad',
                    name: 'يوسف أحمد')));
        room.isOtherTab.value = true;
        await tester.pumpAndSettle();
        await _tap(
            tester, find.byKey(const Key('assignmentClear-nearRevision')));
        room.queueApi.onCompleted = () => room.server.assignments = {
              'ahmad': [_mulkRest, _nuh]
            };
        final pageSave = Completer<Object?>();
        final parts = Completer<Object?>();
        room.server.onRequest = (request) =>
            request.method == 'PATCH' ? pageSave.future : parts.future;
        await tester.tap(_save);
        await tester.pump();
        room.isOtherTab.value = false;
        await tester.pumpAndSettle();

        await _tap(tester, _next);
        await _tap(tester, find.text('جيد'));
        await tester.tap(find.text('حفظ التقييم'));
        await tester.pump();
        await tester.pump();
        expect(_step, findsOneWidget);
        expect(_isEnabled(tester, _notNow), isTrue);

        void endPageSave() => pageSave.complete(null);
        void sendParts() => parts.complete(null);
        isSavedFirst ? endPageSave() : sendParts();
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(_step, findsOneWidget);
        expect(_isEnabled(tester, _notNow), isTrue);
        isSavedFirst ? sendParts() : endPageSave();
        await tester.pumpAndSettle();
        expect(_step, findsOneWidget);
        expect(visibleText('الملك 11–15'), findsOneWidget);

        room.server.onRequest = null;
        await _tap(tester, _save);
        expect(_step, findsNothing);
        expect(room.saved.last, {'new_memorization': rangeJson(67, 11, 15)});
      });
    }

    testWidgets('"Not now" waits for a save on its way', (tester) async {
      final room = await openStep(tester, before: [_mulk], after: [_mulkRest]);
      final answer = Completer<Object?>();
      room.server.onRequest =
          (request) => request.method == 'PATCH' ? answer.future : null;
      await tester.tap(_save);
      await tester.pump();
      expect(find.text('جارٍ الحفظ…'), findsOneWidget);
      expect(_isEnabled(tester, _notNow), isFalse);
      answer.complete(null);
      await tester.pumpAndSettle();
      expect(_step, findsNothing);
      expect(find.text('حُفظ الواجب'), findsOneWidget);
    });

    testWidgets('a part recited in full is empty, with nothing to save',
        (tester) async {
      await openStep(tester, before: [_mulk], after: [_nuh]);
      expect(visibleText('الملك'), findsNothing);
      expect(visibleText('نوح 1–28'), findsOneWidget);
      expect(_isEnabled(tester, _save), isFalse);
      expect(_isEnabled(tester, _notNow), isTrue);
    });

    testWidgets('a failed save keeps the choices and the grade',
        (tester) async {
      final room = await openStep(tester, before: [_mulk], after: [_mulkRest]);
      room.server.onRequest =
          (request) => request.method == 'PATCH' ? 500 : null;
      await _tap(tester, _save);
      expect(find.text('تعذر حفظ الواجب. حاول مرة أخرى.'), findsOneWidget);
      expect(visibleText('الملك 11–15'), findsOneWidget);
      expect(find.text('حُفظ الواجب'), findsNothing);
      expect(room.queueApi.completions, hasLength(1));

      room.server.onRequest = null;
      await _tap(tester, _save);
      expect(_step, findsNothing);
      expect(room.saved, hasLength(2));
    });

    testWidgets('a range being chosen has to be used before saving',
        (tester) async {
      final room = await openStep(tester, before: [_mulk], after: [_mulkRest]);
      await _tap(tester, find.byKey(const Key('assignmentOpen-farRevision')));
      expect(_isEnabled(tester, _save), isFalse);
      expect(visibleText('اختر النطاق المفتوح أو أغلقه'), findsOneWidget);
      await chooseInMenu(tester, 'إلى آية', '5');
      await _tap(tester, find.byKey(const Key('assignmentUseRange')));
      await _tap(tester, _save);
      expect(room.saved, [
        {
          'new_memorization': rangeJson(67, 11, 15),
          'old_revision': rangeJson(1, 1, 5),
        },
      ]);
    });

    testWidgets('a part without an assignment goes on after this turn',
        (tester) async {
      final room = await openStep(tester, before: [], after: []);
      room.server.sessions = [
        sessionJson('now', recitations: [
          recitationJson('turn', type: 'new_memorization', to: 10),
        ]),
      ];
      expect(_isEnabled(tester, _save), isFalse,
          reason: 'nothing is filled in by itself');
      await _tap(tester, _notNow);
      room.queueApi
        ..nextRound()
        ..selected = 'ahmad'
        ..statuses['ahmad'] = 'reciting';
      await room.changeTurn(tester);
      await _grade(tester);
      await _tap(
          tester, find.byKey(const Key('assignmentOpen-newMemorization')));
      expect(visibleText('النطاق: الملك 11–30'), findsOneWidget,
          reason: 'the sessions are read again after every turn');
    });

    testWidgets('a range being chosen survives another turn starting',
        (tester) async {
      final room = await openStep(tester, before: [_mulk], after: [_mulkRest]);
      await _tap(tester, find.byKey(const Key('assignmentOpen-farRevision')));
      await chooseInMenu(tester, 'إلى آية', '5');
      final reads = room.reads;
      room.queueApi.selected = 'maryam';
      room.server.onRequest = (_) => 500;
      await room.changeTurn(tester);
      expect(room.reads, reads);
      expect(visibleText('النطاق: الفاتحة 1–5'), findsOneWidget);

      room.server.onRequest = null;
      await _tap(tester, _notNow);
      expect(room.reads, reads + 1, reason: 'the turn shown now is current');
    });

    testWidgets('waits for the parts as they are after the turn',
        (tester) async {
      final room = AssignmentRoom()
        ..server.assignments = {
          'ahmad': [_mulk]
        };
      await room.pump(tester);
      final answer = Completer<Object?>();
      room.server.onRequest = (_) => answer.future;
      await _tap(tester, _next);
      await _tap(tester, find.text('جيد'));
      await tester.tap(find.text('حفظ التقييم'));
      await tester.pump();
      await tester.pump();
      expect(_step, findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.byType(AssignmentParts), findsNothing);
      expect(_isEnabled(tester, _notNow), isTrue);

      answer.complete({
        'data': [
          {
            'student_id': 'ahmad',
            'parts': [_mulkRest]
          }
        ]
      });
      await tester.pumpAndSettle();
      expect(visibleText('الملك 11–15'), findsOneWidget);
      expect(_isEnabled(tester, _save), isTrue);
    });

    testWidgets('a failed load can be tried again or left', (tester) async {
      final room = AssignmentRoom()
        ..server.assignments = {
          'ahmad': [_mulk]
        };
      await room.pump(tester);
      room.queueApi.onCompleted = () {
        room.server
          ..assignments = {
            'ahmad': [_mulkRest]
          }
          ..onRequest = (_) => 500;
      };
      await _grade(tester);
      expect(find.text('تعذر تحميل واجب المرة القادمة.'), findsOneWidget);
      expect(_isEnabled(tester, _notNow), isTrue);
      room.server.onRequest = null;
      await _tap(tester, find.byKey(const Key('progressRefresh')));
      expect(visibleText('الملك 11–15'), findsOneWidget);
      expect(find.text('الباقي'), findsOneWidget);
    });

    testWidgets('does not stay for a person who is not a current student',
        (tester) async {
      final room = AssignmentRoom()..server.assignments = {};
      await room.pump(tester);
      await _grade(tester);
      expect(_step, findsNothing);
      expect(find.text('التالي: مريم علي'), findsOneWidget);
    });

    testWidgets('says so when the student left before saving', (tester) async {
      final room = await openStep(tester, before: [_mulk], after: [_mulkRest]);
      room.server.onRequest = (request) {
        if (request.method != 'PATCH') return null;
        room.server.assignments = {};
        return 403;
      };
      await _tap(tester, _save);
      expect(visibleText('لم يُحفظ الواجب.'), findsOneWidget);
      expect(_isEnabled(tester, _save), isFalse);
      await _tap(tester, _notNow);
      expect(_step, findsNothing);
    });

    testWidgets('does not open when the turn was not completed',
        (tester) async {
      final room = AssignmentRoom();
      await room.pump(tester);
      room.queueApi.completeFailure = StateError('offline');
      await _grade(tester);
      expect(_step, findsNothing);
      expect(find.text('حفظ التقييم'), findsOneWidget);
    });

    testWidgets('keeps the choices while people are shown', (tester) async {
      await openStep(tester, before: [_mulk], after: [_mulkRest]);
      await _tap(
          tester, find.byKey(const Key('assignmentClear-newMemorization')));
      final people = find.byKey(const Key('sessionRoomPeople'));
      await _tap(tester, people);
      await _tap(tester, people);
      expect(_step, findsOneWidget);
      expect(visibleText('الملك'), findsNothing);
      expect(_isEnabled(tester, _save), isTrue);
    });

    for (final rtl in [true, false]) {
      testWidgets('fits 320dp at 200% text, rtl: $rtl', (tester) async {
        await useSmallPhone(tester);
        final semantics = tester.ensureSemantics();
        await openStep(tester,
            before: [_mulk],
            after: [_mulkRest, _nuhRest],
            rtl: rtl,
            textScale: 2,
            size: smallPhone);
        expect(_step, findsOneWidget);
        await _tap(tester, find.byKey(const Key('assignmentOpen-farRevision')));
        await _tap(tester, find.byKey(const Key('assignmentUseRange')));
        // A row cut by the edge of the list would count as too small.
        tester.view.physicalSize = const Size(320, 2400);
        await tester.pumpAndSettle();
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        tester.view.physicalSize = smallPhone;
        await tester.pumpAndSettle();
        await tapReachable(tester, _save);
        expect(_step, findsNothing);
        semantics.dispose();
      });

      testWidgets('a turn whose assignment did not load fits too, rtl: $rtl',
          (tester) async {
        await useSmallPhone(tester);
        final room = AssignmentRoom()..server.onRequest = (_) => 500;
        await room.pump(tester, rtl: rtl, textScale: 2, size: smallPhone);
        await expectReachable(
            tester, find.byKey(const Key('queueRetryAssignments')));
      });
    }
  });
}
