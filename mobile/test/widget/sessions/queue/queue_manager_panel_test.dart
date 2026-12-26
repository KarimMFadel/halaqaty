import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/sessions/data/queue_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/queue/queue_manager_panel.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room/room_stage.dart';

import '../../progress/progress_test_app.dart';

void main() {
  group('a student who asked to skip the turn', () {
    for (final (direction, line, accept, keep) in [
      (TextDirection.rtl, 'يعتذر عن هذا الدور', 'قبول الاعتذار', 'إبقاء الدور'),
      (TextDirection.ltr, 'Wants to skip this turn', 'Accept', 'Keep the turn'),
    ]) {
      testWidgets('is answered from the row in $direction', (tester) async {
        final actions = <String>[];
        await tester.pumpWidget(_panel(
            direction: direction,
            queue: _queueState(entryStatus: 'waiting', optOut: 'pending'),
            actions: actions));

        expect(find.text(line), findsOneWidget);
        await tester.tap(find.text(accept));
        await tester.tap(find.text(keep));
        expect(actions, ['answer entry-1 true', 'answer entry-1 false']);
      });
    }

    testWidgets('is announced by name with large targets', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(_panel(
          direction: TextDirection.rtl,
          queue: _queueState(entryStatus: 'waiting', optOut: 'pending'),
          actions: []));
      expect(
          tester
              .getSemantics(find.bySemanticsLabel('مريم: يعتذر عن هذا الدور'))
              .flagsCollection
              .isLiveRegion,
          isTrue);
      for (final label in ['قبول اعتذار مريم', 'إبقاء دور مريم']) {
        final button = find.bySemanticsLabel(label);
        expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
      }
      semantics.dispose();
    });

    testWidgets('cannot be answered twice or while reconnecting',
        (tester) async {
      for (final (isAnswering, status) in [
        (true, QueueManagerPanelStatus.ready),
        (false, QueueManagerPanelStatus.reconnecting),
      ]) {
        final actions = <String>[];
        await tester.pumpWidget(_panel(
            direction: TextDirection.ltr,
            queue: _queueState(entryStatus: 'waiting', optOut: 'pending'),
            status: status,
            isAnsweringOptOut: isAnswering,
            actions: actions));
        await tester.tap(find.text('Accept'));
        await tester.tap(find.text('Keep the turn'));
        expect(actions, isEmpty);
      }
    });

    testWidgets('fits a narrow screen with the largest text', (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 3000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(_panel(
          direction: TextDirection.rtl,
          queue: _queueState(entryStatus: 'waiting', optOut: 'pending'),
          actions: []));
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('no request, nothing to answer', (tester) async {
    await tester.pumpWidget(_panel(
        direction: TextDirection.ltr,
        queue: _queueState(entryStatus: 'waiting'),
        actions: []));
    expect(find.text('Wants to skip this turn'), findsNothing);
  });

  group("the current student's assignment", () {
    const due = (surahId: 2, fromAyah: 1, toSurahId: 2, toAyah: 3);
    final shown = find.byKey(const Key('queueDueAssignment'));
    final retry = find.byKey(const Key('queueRetryAssignments'));

    testWidgets('shows by their name while chosen and reciting',
        (tester) async {
      for (final status in ['selected', 'reciting']) {
        await tester.pumpWidget(_panel(
            direction: TextDirection.rtl,
            queue: _queueState(entryStatus: status),
            dueRange: due,
            actions: []));
        expect(find.text('واجب مريم: مراجعة قريبة'), findsOneWidget);
        expect(find.descendant(of: shown, matching: visibleText('البقرة 1–3')),
            findsOneWidget);
      }
    });

    testWidgets('without grades, finishing asks for the range only with one',
        (tester) async {
      for (final (range, action) in [
        (due, 'grade entry-1'),
        (null, 'complete entry-1'),
      ]) {
        final actions = <String>[];
        await tester.pumpWidget(_panel(
            direction: TextDirection.ltr,
            queue: _queueState(entryStatus: 'reciting'),
            dueRange: range,
            actions: actions));
        await tester.tap(find.text('Finish recitation'));
        expect(actions, [action]);
        expect(shown, range == null ? findsNothing : findsOneWidget);
      }
    });

    testWidgets('is confirmed in place, with no grade', (tester) async {
      final actions = <String>[];
      await tester.pumpWidget(_panel(
          direction: TextDirection.ltr,
          queue: _queueState(entryStatus: 'reciting'),
          gradingEntryId: 'entry-1',
          dueRange: due,
          actions: actions));
      expect(find.text('Excellent'), findsNothing);
      await tester.tap(find.text('Back'));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(visibleText('Confirm: Al-Baqarah 1–3'));
      expect(actions, ['back', 'save entry-1 null 1–3']);
    });

    testWidgets('that did not load is said, and blocks nothing',
        (tester) async {
      for (final gradingEntryId in [null, 'entry-1']) {
        final actions = <String>[];
        await tester.pumpWidget(_panel(
            direction: TextDirection.ltr,
            queue: _queueState(entryStatus: 'reciting', gradingRequired: true),
            gradingEntryId: gradingEntryId,
            assignmentsFailed: true,
            actions: actions));
        expect(
            find.textContaining('Could not load the student'), findsOneWidget);
        await tester.tap(retry);
        expect(actions, ['retry']);
      }
      final actions = <String>[];
      await tester.pumpWidget(_panel(
          direction: TextDirection.ltr,
          queue: _queueState(entryStatus: 'reciting'),
          assignmentsFailed: true,
          actions: actions));
      await tester.tap(find.text('Finish recitation'));
      expect(actions, ['complete entry-1']);
    });

    testWidgets('is not mentioned in a test round or between turns',
        (tester) async {
      for (final queue in [
        _queueState(entryStatus: 'reciting', roundType: 'test'),
        _queueState(entryStatus: 'waiting'),
      ]) {
        await tester.pumpWidget(_panel(
            direction: TextDirection.ltr,
            queue: queue,
            assignmentsFailed: true,
            actions: []));
        expect(retry, findsNothing);
        expect(shown, findsNothing);
      }
    });
  });

  group('a manager who was the student of a turn', () {
    testWidgets('cannot grade it', (tester) async {
      final actions = <String>[];
      await tester.pumpWidget(_panel(
          direction: TextDirection.ltr,
          currentUserId: 'student-1',
          queue: _queueState(entryStatus: 'reciting', gradingRequired: true),
          actions: actions));
      final finish = find.widgetWithText(FilledButton, 'Finish recitation');
      expect(tester.widget<FilledButton>(finish).onPressed, isNull);
    });

    testWidgets('cannot correct its grade', (tester) async {
      await tester.pumpWidget(_panel(
          direction: TextDirection.ltr,
          currentUserId: 'student-1',
          queue: _queueState(entryStatus: 'completed', grade: 'good'),
          actions: []));
      expect(find.byIcon(Icons.edit_outlined), findsNothing);
    });

    testWidgets('can still finish a turn without a grade', (tester) async {
      final actions = <String>[];
      await tester.pumpWidget(_panel(
          direction: TextDirection.ltr,
          currentUserId: 'student-1',
          queue: _queueState(entryStatus: 'reciting'),
          actions: actions));
      await tester.tap(find.text('Finish recitation'));
      expect(actions, ['complete entry-1']);
    });
  });

  group('an erased student (FR-056)', () {
    for (final (direction, label) in [
      (TextDirection.ltr, 'Deleted user'),
      (TextDirection.rtl, 'مستخدم محذوف'),
    ]) {
      testWidgets('is shown as a deleted user, never regraded ($direction)',
          (tester) async {
        await tester.pumpWidget(_panel(
            direction: direction,
            currentUserId: 'teacher-1',
            queue: _queueState(
                entryStatus: 'completed', grade: 'good', erased: true),
            actions: []));
        expect(find.text(label), findsOneWidget);
        expect(find.byIcon(Icons.edit_outlined), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a selected turn is announced as a deleted user',
        (tester) async {
      await tester.pumpWidget(_panel(
          direction: TextDirection.ltr,
          currentUserId: 'teacher-1',
          queue: _queueState(entryStatus: 'selected', erased: true),
          actions: []));
      expect(find.textContaining('Deleted user'), findsWidgets);
    });
  });

  testWidgets('another manager can correct the grade', (tester) async {
    final actions = <String>[];
    await tester.pumpWidget(_panel(
        direction: TextDirection.ltr,
        currentUserId: 'teacher-1',
        queue: _queueState(entryStatus: 'completed', grade: 'good'),
        actions: actions));
    await tester.tap(find.byIcon(Icons.edit_outlined));
    expect(actions, ['correct entry-1']);
  });

  for (final (status, english, arabic) in [
    ('completed', 'Completed', 'تمت التلاوة'),
    ('opted_out', 'Opted out', 'معتذر'),
  ]) {
    testWidgets('a $status turn is named in both languages', (tester) async {
      for (final direction in TextDirection.values) {
        await tester.pumpWidget(_panel(
            direction: direction,
            queue: _queueState(entryStatus: status),
            actions: []));
        expect(find.text(direction == TextDirection.rtl ? arabic : english),
            findsOneWidget);
      }
    });
  }

  testWidgets('the current place in the order uses the green accent',
      (tester) async {
    await tester.pumpWidget(_panel(
        direction: TextDirection.ltr,
        theme: halaqatyDarkTheme(),
        queue: _queueState(entryStatus: 'reciting'),
        actions: []));
    final place = tester.widget<Container>(find
        .ancestor(of: find.text('1'), matching: find.byType(Container))
        .first);
    expect((place.decoration! as BoxDecoration).color,
        halaqatyDarkTheme().colorScheme.primary);
  });

  group('F-020 T027: one next step', () {
    Finder main(String label) => find.widgetWithText(FilledButton, label);
    final beside = find.byKey(const Key('queueBesideStep'));

    testWidgets('a session with no round yet can prepare one', (tester) async {
      final actions = <String>[];
      await tester.pumpWidget(_panel(
        direction: TextDirection.ltr,
        queue: null,
        status: QueueManagerPanelStatus.empty,
        actions: actions,
      ));
      await tester.tap(main('Prepare a round'));
      await tester.pumpAndSettle();

      expect(actions, ['prepare']);
    });

    for (final (moment, queue, mainLabel, besideLabel) in [
      ('no round', null, 'Prepare a round', null),
      (
        'nobody chosen',
        _queueState(entryStatus: 'waiting'),
        'Next: مريم',
        null
      ),
      (
        'student chosen',
        _queueState(entryStatus: 'selected'),
        'Start recitation',
        'Skip'
      ),
      (
        'reciting',
        _queueState(entryStatus: 'reciting'),
        'Finish recitation',
        'Skip'
      ),
      (
        'every turn ended, round 2 prepared',
        _queueState(entryStatus: 'completed', nextPrepared: 2),
        'Start round 2',
        null
      ),
      (
        'every turn ended, none prepared',
        _queueState(entryStatus: 'completed'),
        'Prepare a new round',
        null
      ),
    ]) {
      testWidgets('$moment: exactly its buttons', (tester) async {
        await tester.pumpWidget(
            _panel(direction: TextDirection.ltr, queue: queue, actions: []));
        expect(main(mainLabel), findsOneWidget);
        expect(find.byType(FilledButton), findsOneWidget);
        if (besideLabel == null) {
          expect(beside, findsNothing);
        } else {
          expect(find.descendant(of: beside, matching: find.text(besideLabel)),
              findsOneWidget);
        }
      });
    }

    testWidgets('grading: Save grade, with Back that keeps the turn',
        (tester) async {
      final actions = <String>[];
      await tester.pumpWidget(_panel(
          direction: TextDirection.ltr,
          queue: _queueState(entryStatus: 'reciting', gradingRequired: true),
          gradingEntryId: 'entry-1',
          actions: actions));
      expect(find.text('Save grade'), findsOneWidget);
      await tester.tap(find.text('Back'));
      await tester.tap(find.text('Good'));
      await tester.pump();
      await tester.tap(find.text('Save grade'));
      expect(actions, ['back', 'save entry-1 good']);
    });

    testWidgets('the main button acts at once, with nothing asked',
        (tester) async {
      final actions = <String>[];
      for (final (queue, label) in [
        (null, 'Prepare a round'),
        (_queueState(entryStatus: 'waiting'), 'Next: مريم'),
        (_queueState(entryStatus: 'selected'), 'Start recitation'),
        (_queueState(entryStatus: 'reciting'), 'Finish recitation'),
        (
          _queueState(entryStatus: 'reciting', gradingRequired: true),
          'Finish recitation'
        ),
        (
          _queueState(entryStatus: 'completed', nextPrepared: 2),
          'Start round 2'
        ),
        (_queueState(entryStatus: 'completed'), 'Prepare a new round'),
      ]) {
        await tester.pumpWidget(_panel(
            direction: TextDirection.ltr, queue: queue, actions: actions));
        await tester.tap(main(label));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
      }
      expect(actions, [
        'prepare',
        'advance',
        'start',
        'complete entry-1',
        'grade entry-1',
        'finish',
        'prepare',
      ]);
    });

    testWidgets('Skip before the start needs no confirmation', (tester) async {
      final actions = <String>[];
      await tester.pumpWidget(_panel(
          direction: TextDirection.ltr,
          queue: _queueState(entryStatus: 'selected'),
          actions: actions));
      await tester.tap(beside);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(actions, ['skip']);
    });

    for (final (direction, title, confirm) in [
      (TextDirection.ltr, "Skip مريم's turn?", 'Skip'),
      (TextDirection.rtl, 'تخطي دور مريم؟', 'تخطي'),
    ]) {
      testWidgets('skipping someone reciting asks once, by name ($direction)',
          (tester) async {
        final actions = <String>[];
        await tester.pumpWidget(_panel(
            direction: direction,
            queue: _queueState(entryStatus: 'reciting'),
            actions: actions));
        final dialogButton = find.descendant(
            of: find.byType(AlertDialog), matching: find.text(confirm));

        await tester.tap(beside);
        await tester.pumpAndSettle();
        expect(find.text(title), findsOneWidget);
        await tester.tap(find.descendant(
            of: find.byType(AlertDialog), matching: find.byType(TextButton)));
        await tester.pumpAndSettle();
        expect(actions, isEmpty);

        await tester.tap(beside);
        await tester.pumpAndSettle();
        await tester.tap(dialogButton);
        await tester.pumpAndSettle();
        expect(actions, ['skip']);
      });
    }

    testWidgets('Manage round names its round; Choose the next keeps the turn',
        (tester) async {
      final actions = <String>[];
      await tester.pumpWidget(_panel(
          direction: TextDirection.ltr,
          queue: _queueState(entryStatus: 'selected'),
          actions: actions));
      await tester.tap(find.byKey(const Key('queueManageRound')));
      await tester.pumpAndSettle();
      for (final item in [
        'Prepare round 2',
        'مريم keeps their turn',
        'Queue settings',
        'Finish round 1'
      ]) {
        expect(find.text(item), findsOneWidget);
      }
      await tester.tap(find.text('Choose the next student'));
      await tester.pumpAndSettle();
      expect(actions, ['advance']);
    });

    testWidgets('choosing the next is offered only before the start',
        (tester) async {
      await tester.pumpWidget(_panel(
          direction: TextDirection.ltr,
          queue: _queueState(entryStatus: 'reciting'),
          actions: []));
      await tester.tap(find.byKey(const Key('queueManageRound')));
      await tester.pumpAndSettle();
      expect(find.text('Choose the next student'), findsNothing);
    });

    testWidgets('finishing asks first and states what happens', (tester) async {
      final actions = <String>[];
      await tester.pumpWidget(_panel(
          direction: TextDirection.ltr,
          queue: _queueState(
              entryStatus: 'reciting',
              more: [_extraEntry('entry-2', 'Ali', 2, 'waiting')],
              nextPrepared: 2,
              unfinished: 'preserve_last_state'),
          actions: actions));
      await tester.tap(find.byKey(const Key('queueManageRound')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Finish round 1 and start round 2'));
      await tester.pumpAndSettle();

      for (final line in [
        'Finish round 1?',
        'مريم is reciting now.',
        'Still waiting: 1',
        'Unfinished turns stay as they are.',
        'Grades are kept, and this cannot be undone.',
      ]) {
        expect(find.text(line), findsOneWidget);
      }
      await tester.tap(find.text('Finish round 1 and start round 2'));
      await tester.pumpAndSettle();
      expect(actions, ['finish']);
    });

    testWidgets('finishing with none prepared only finishes, in Arabic',
        (tester) async {
      final actions = <String>[];
      await tester.pumpWidget(_panel(
          direction: TextDirection.rtl,
          queue: _queueState(entryStatus: 'waiting'),
          actions: actions));
      await tester.tap(find.byKey(const Key('queueManageRound')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('إنهاء الجولة 1'));
      await tester.pumpAndSettle();
      expect(
          find.text('الأدوار التي لم تكتمل ستُسجَّل كمتخطاة.'), findsOneWidget);
      await tester.tap(find.descendant(
          of: find.byType(AlertDialog), matching: find.text('إنهاء الجولة 1')));
      await tester.pumpAndSettle();
      expect(actions, ['finish']);
    });

    testWidgets('the prepared round is shown and its order can change',
        (tester) async {
      final actions = <String>[];
      await tester.pumpWidget(_panel(
          direction: TextDirection.ltr,
          queue: _queueState(entryStatus: 'reciting', nextPrepared: 2),
          actions: actions));
      expect(find.byKey(const Key('queueNextPrepared')), findsOneWidget);
      await tester.tap(find.byKey(const Key('queueManageRound')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Change the order of round 2'));
      await tester.pumpAndSettle();
      expect(actions, ['reorder round-2 v2']);
    });

    testWidgets('while grading, only the grade and the current turn show',
        (tester) async {
      await tester.pumpWidget(_panel(
          direction: TextDirection.ltr,
          queue: _queueState(
              entryStatus: 'reciting',
              gradingRequired: true,
              more: [
                _extraEntry('entry-2', 'Ali', 2, 'waiting', optOut: 'pending')
              ]),
          gradingEntryId: 'entry-1',
          actions: []));
      expect(find.text('Grade: مريم'), findsOneWidget);
      expect(find.byKey(roomCircleKey), findsNothing);
      expect(find.text('Ali'), findsNothing);
      expect(find.text('Save grade'), findsOneWidget);
    });

    testWidgets('fits 320 dp at 200% text in both directions', (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 3000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final direction in TextDirection.values) {
        await tester.pumpWidget(_panel(
            direction: direction,
            theme: halaqatyLightTheme(),
            queue: _queueState(entryStatus: 'reciting', nextPrepared: 2),
            actions: []));
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('Arabic labels and summary', (tester) async {
      await tester.pumpWidget(_panel(
          direction: TextDirection.rtl,
          queue: _queueState(entryStatus: 'waiting'),
          actions: []));
      expect(find.text('التالي: مريم'), findsOneWidget);
      expect(find.text('إدارة الجولة'), findsOneWidget);
    });
  });

  testWidgets('renders loading, empty, recoverable, and terminal states',
      (tester) async {
    final semantics = tester.ensureSemantics();
    final cases = [
      (
        status: QueueManagerPanelStatus.loading,
        queue: null,
        message: 'جارٍ تحميل قائمة التلاوة...',
      ),
      (
        status: QueueManagerPanelStatus.empty,
        queue: null,
        message: 'لم تبدأ جولة بعد',
      ),
      (
        status: QueueManagerPanelStatus.recoverableError,
        queue: _queueState(entryStatus: 'waiting'),
        message: 'تعذر تحديث قائمة التلاوة',
      ),
      (
        status: QueueManagerPanelStatus.terminal,
        queue: _queueState(entryStatus: 'waiting'),
        message: 'انتهت جولة التلاوة',
      ),
    ];

    for (final testCase in cases) {
      await tester.pumpWidget(_panel(
        direction: TextDirection.rtl,
        queue: testCase.queue,
        status: testCase.status,
        actions: <String>[],
      ));

      expect(find.text(testCase.message), findsOneWidget);
    }

    semantics.dispose();
  });

  testWidgets('summarizes the active round', (tester) async {
    await tester.pumpWidget(_panel(
      direction: TextDirection.ltr,
      queue: _queueState(entryStatus: 'selected'),
      actions: <String>[],
    ));
    expect(find.text('Round 1 · Near revision'), findsOneWidget);
    expect(visibleText('Al-Baqarah 1–5'), findsOneWidget);
  });

  testWidgets('renders localized grade copy, never the raw contract value',
      (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(_panel(
      direction: TextDirection.rtl,
      queue: _queueState(entryStatus: 'completed', grade: 'excellent'),
      actions: <String>[],
    ));

    expect(find.text('ممتاز'), findsOneWidget);
    expect(find.text('excellent'), findsNothing);
    expect(find.bySemanticsLabel('التقييم ممتاز'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('prepared round displays authoritative order and empty state',
      (tester) async {
    await tester.pumpWidget(_panel(
      direction: TextDirection.ltr,
      queue:
          _queueState(entryStatus: 'waiting', lifecycle: 'prepared', preorder: [
        {'student_id': 'second', 'student_name': 'Sara', 'position': 2},
        {'student_id': 'first', 'student_name': 'Ali', 'position': 1},
      ]),
      actions: <String>[],
    ));
    expect(tester.getTopLeft(find.text('Ali')).dy,
        lessThan(tester.getTopLeft(find.text('Sara')).dy));

    await tester.pumpWidget(_panel(
      direction: TextDirection.ltr,
      queue: _queueState(entryStatus: 'waiting', lifecycle: 'prepared'),
      actions: <String>[],
    ));
    expect(find.text('No students in the prepared round'), findsOneWidget);
  });
}

Widget _panel({
  required TextDirection direction,
  ThemeData? theme,
  required QueueState? queue,
  required List<String> actions,
  QueueManagerPanelStatus status = QueueManagerPanelStatus.ready,
  String? currentUserId,
  String? gradingEntryId,
  bool isAnsweringOptOut = false,
  RecitationRange? dueRange,
  bool assignmentsFailed = false,
}) =>
    MaterialApp(
      theme: theme,
      home: Directionality(
        textDirection: direction,
        child: Scaffold(
          body: SizedBox.expand(
            child: QueueManagerPanel(
              queue: queue,
              status: status,
              currentUserId: currentUserId,
              gradingEntryId: gradingEntryId,
              dueRange: dueRange,
              onRetryAssignments:
                  assignmentsFailed ? () => actions.add('retry') : null,
              onPrepare: () => actions.add('prepare'),
              onCorrect: (id) => actions.add('correct $id'),
              onReorder: (target) =>
                  actions.add('reorder ${target.roundId} v${target.version}'),
              onMove: () => actions.add('move'),
              onAdvance: () => actions.add('advance'),
              onStart: () => actions.add('start'),
              onSkip: () => actions.add('skip'),
              onBeginGrading: (id) => actions.add('grade $id'),
              onCompleteWithoutGrade: (id) => actions.add('complete $id'),
              onSaveGrade: (id, grade, notes, range) => actions.add(
                  'save $id $grade'
                  '${range == null ? '' : ' ${range.fromAyah}–${range.toAyah}'}'),
              onCancelGrading: () => actions.add('back'),
              onFinishRound: () => actions.add('finish'),
              onEditPolicy: () => actions.add('policy'),
              isAnsweringOptOut: isAnsweringOptOut,
              onAnswerOptOut: (id, approve) =>
                  actions.add('answer $id $approve'),
            ),
          ),
        ),
      ),
    );

QueueState _queueState({
  required String entryStatus,
  String? optOut,
  String? grade,
  String lifecycle = 'active',
  List<Map<String, dynamic>> preorder = const [],
  bool gradingRequired = false,
  bool erased = false,
  List<Map<String, dynamic>> more = const [],
  int? nextPrepared,
  String unfinished = 'mark_unfinished_skipped',
  String roundType = 'revision',
}) =>
    QueueState.fromJson({
      'session_id': 'session-1',
      'round_id': 'round-1',
      'round_number': 1,
      'round_type': roundType,
      'lifecycle': lifecycle,
      'surah_id': 2,
      'from_ayah': 1,
      'to_ayah': 5,
      'grading_required': gradingRequired,
      'selected_entry_id':
          entryStatus == 'reciting' || entryStatus == 'selected'
              ? 'entry-1'
              : null,
      'version': 1,
      'policy': {
        'population': 'present_at_activation',
        'unfinished_finalization': unfinished,
        'opt_out': 'approval_required',
        'grade_visibility': 'managers_and_student',
        'grade_correction': 'audited_any_time',
        'version': 1,
      },
      'preorder': preorder,
      if (nextPrepared != null)
        'next_prepared_round': {
          'round_id': 'round-$nextPrepared',
          'round_number': nextPrepared,
          'round_type': 'revision',
          'version': 2,
          'surah_id': 2,
          'from_ayah': 6,
          'to_ayah': 10,
          'grading_required': false,
          'preorder': [
            {'student_id': 's1', 'student_name': 'Ali', 'position': 1},
            {'student_id': 's2', 'student_name': 'Sara', 'position': 2},
          ],
        },
      'entries': [
        {
          'id': 'entry-1',
          'student_id': erased ? null : 'student-1',
          'student_name': erased ? null : 'مريم',
          'position': 1,
          // The chosen turn is a waiting entry named by selected_entry_id.
          'status': entryStatus == 'selected' ? 'waiting' : entryStatus,
          'grade': grade,
          if (optOut != null)
            'opt_out_request': {'id': 'request-1', 'status': optOut},
          'version': 1,
        },
        ...more,
      ],
    });

Map<String, dynamic> _extraEntry(
  String id,
  String name,
  int position,
  String status, {
  String? optOut,
}) =>
    {
      'id': id,
      'student_id': 'student-$id',
      'student_name': name,
      'position': position,
      'status': status,
      if (optOut != null)
        'opt_out_request': {'id': 'request-$id', 'status': optOut},
      'version': 1,
    };
