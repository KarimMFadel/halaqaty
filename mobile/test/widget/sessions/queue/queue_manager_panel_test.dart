import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/sessions/data/queue_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/queue/queue_manager_panel.dart';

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

  group('a manager who was the student of a turn', () {
    testWidgets('cannot grade it', (tester) async {
      final actions = <String>[];
      await tester.pumpWidget(_panel(
          direction: TextDirection.ltr,
          currentUserId: 'student-1',
          queue: _queueState(entryStatus: 'reciting', gradingRequired: true),
          actions: actions));
      final complete = find.widgetWithText(FilledButton, 'Complete turn');
      expect(tester.widget<FilledButton>(complete).onPressed, isNull);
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
      await tester.tap(find.text('Complete turn'));
      expect(actions, ['complete']);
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

  testWidgets('dark queue positions use the green accent', (tester) async {
    await tester.pumpWidget(_panel(
        direction: TextDirection.ltr,
        theme: halaqatyDarkTheme(),
        queue: _queueState(entryStatus: 'waiting'),
        actions: []));
    expect(tester.widget<Text>(find.text('1. ')).style?.color,
        halaqatyDarkTheme().colorScheme.primary);
  });

  testWidgets(
      'RTL manager panel exposes Arabic queue controls, status, and turn announcement',
      (tester) async {
    final semantics = tester.ensureSemantics();
    final actions = <String>[];
    await tester.pumpWidget(_panel(
      direction: TextDirection.rtl,
      queue: _queueState(entryStatus: 'reciting'),
      actions: actions,
    ));

    for (final label in [
      'إعداد الجولة',
      'إعادة ترتيب الدور',
      'نقل الطالب',
      'اختيار التالي',
      'بدء التلاوة',
      'تخطي الدور',
      'إعادة تعيين الجولة',
      'سياسة القائمة',
    ]) {
      expect(find.bySemanticsLabel(label), findsOneWidget);
    }
    expect(find.bySemanticsLabel('الموضع 1'), findsOneWidget);
    expect(find.bySemanticsLabel('يتلو الآن'), findsOneWidget);
    expect(find.bySemanticsLabel('دور التلاوة الحالي: مريم'), findsOneWidget);

    final announcement =
        tester.getSemantics(find.bySemanticsLabel('دور التلاوة الحالي: مريم'));
    expect(
      announcement.flagsCollection.isLiveRegion,
      isTrue,
    );

    for (final label in ['إعداد الجولة', 'بدء التلاوة', 'تخطي الدور']) {
      final size = tester.getSize(find.bySemanticsLabel(label));
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
    }

    await tester.tap(find.bySemanticsLabel('إعداد الجولة'));
    final reorder = find.widgetWithText(OutlinedButton, 'إعادة ترتيب الدور');
    expect(tester.widget<OutlinedButton>(reorder).onPressed, isNull);
    await tester.tap(find.bySemanticsLabel('نقل الطالب'));
    await tester.tap(find.bySemanticsLabel('اختيار التالي'));
    await tester.tap(find.bySemanticsLabel('بدء التلاوة'));
    await tester.tap(find.bySemanticsLabel('تخطي الدور'));
    await tester.tap(find.bySemanticsLabel('إعادة تعيين الجولة'));
    await tester.tap(find.bySemanticsLabel('سياسة القائمة'));

    expect(actions, [
      'prepare',
      'move',
      'advance',
      'start',
      'skip',
      'reset',
      'policy',
    ]);
    semantics.dispose();
  });

  testWidgets('LTR manager panel retains the same queue controls',
      (tester) async {
    final semantics = tester.ensureSemantics();
    final actions = <String>[];
    await tester.pumpWidget(_panel(
      direction: TextDirection.ltr,
      queue: _queueState(entryStatus: 'waiting'),
      actions: actions,
    ));

    for (final label in [
      'Prepare round',
      'Reorder queue',
      'Move student',
      'Select next',
      'Start recitation',
      'Skip turn',
      'Reset round',
      'Queue policy',
    ]) {
      expect(find.bySemanticsLabel(label), findsOneWidget);
    }
    expect(find.bySemanticsLabel('Position 1'), findsOneWidget);
    expect(find.bySemanticsLabel('Waiting'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Select next'));
    await tester.tap(find.bySemanticsLabel('Start recitation'));
    await tester.tap(find.bySemanticsLabel('Reset round'));
    expect(actions, ['advance', 'start', 'reset']);
    semantics.dispose();
  });

  testWidgets(
      'renders loading, empty, reconnecting, recoverable, and terminal states',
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
        message: 'لا توجد جولة تلاوة حالية',
      ),
      (
        status: QueueManagerPanelStatus.reconnecting,
        queue: _queueState(entryStatus: 'waiting'),
        message: 'جارٍ إعادة الاتصال بقائمة التلاوة...',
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

    await tester.pumpWidget(_panel(
      direction: TextDirection.rtl,
      queue: _queueState(entryStatus: 'waiting'),
      status: QueueManagerPanelStatus.recoverableError,
      actions: <String>[],
    ));
    expect(find.bySemanticsLabel('تخطي الدور'), findsOneWidget);
    expect(find.bySemanticsLabel('سياسة القائمة'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets(
      'prioritizes the dominant next action and summarizes the active round',
      (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(_panel(
      direction: TextDirection.ltr,
      queue: _queueState(entryStatus: 'selected'),
      actions: <String>[],
    ));

    expect(visibleText('Round 1 · Revision · Al-Baqarah 1–5'), findsOneWidget);
    expect(
      find.widgetWithText(FilledButton, 'Start recitation'),
      findsOneWidget,
    );
    expect(
      find.widgetWithText(OutlinedButton, 'Reorder queue'),
      findsOneWidget,
    );
    semantics.dispose();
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
    expect(find.text('1. Ali'), findsOneWidget);
    expect(find.text('2. Sara'), findsOneWidget);
    expect(tester.getTopLeft(find.text('1. Ali')).dy,
        lessThan(tester.getTopLeft(find.text('2. Sara')).dy));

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
  bool isAnsweringOptOut = false,
}) =>
    MaterialApp(
      theme: theme,
      home: Directionality(
        textDirection: direction,
        child: Scaffold(
          body: QueueManagerPanel(
            queue: queue,
            status: status,
            currentUserId: currentUserId,
            onPrepare: () => actions.add('prepare'),
            onComplete: () => actions.add('complete'),
            onCorrect: (id) => actions.add('correct $id'),
            onReorder: () => actions.add('reorder'),
            onMove: () => actions.add('move'),
            onAdvance: () => actions.add('advance'),
            onStart: () => actions.add('start'),
            onSkip: () => actions.add('skip'),
            onReset: () => actions.add('reset'),
            onEditPolicy: () => actions.add('policy'),
            isAnsweringOptOut: isAnsweringOptOut,
            onAnswerOptOut: (id, approve) => actions.add('answer $id $approve'),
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
}) =>
    QueueState.fromJson({
      'session_id': 'session-1',
      'round_id': 'round-1',
      'round_number': 1,
      'round_type': 'revision',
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
        'unfinished_finalization': 'mark_unfinished_skipped',
        'opt_out': 'approval_required',
        'grade_visibility': 'managers_and_student',
        'grade_correction': 'audited_any_time',
        'version': 1,
      },
      'preorder': preorder,
      'entries': [
        {
          'id': 'entry-1',
          'student_id': erased ? null : 'student-1',
          'student_name': erased ? null : 'مريم',
          'position': 1,
          'status': entryStatus,
          'grade': grade,
          if (optOut != null)
            'opt_out_request': {'id': 'request-1', 'status': optOut},
          'version': 1,
        },
      ],
    });
