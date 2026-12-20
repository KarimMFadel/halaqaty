import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';
import 'package:halaqaty_mobile/features/sessions/application/media_session.dart';
import 'package:halaqaty_mobile/features/sessions/application/queue_controller.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/data/queue_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/data/realtime_session_client.dart';
import 'package:halaqaty_mobile/features/sessions/data/session_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_screen.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

import '../../helpers/fake_session_media.dart';
import '../progress/progress_test_app.dart';

const _sessionId = 'queue-dialog-session';

void main() {
  testWidgets('prepare validates the round range with English feedback',
      (tester) async {
    final semantics = tester.ensureSemantics();
    final fixture = await _pumpManagerRoom(tester);
    addTearDown(fixture.queue.dispose);

    await tester.tap(find.bySemanticsLabel('Prepare round'));
    await tester.pumpAndSettle();

    final roundTypeSemantics =
        tester.getSemantics(find.byType(DropdownButton<String>));
    expect(roundTypeSemantics.getSemanticsData().hasAction(SemanticsAction.tap),
        isTrue);

    await tester.enterText(_editableWithin('Surah number'), '0');
    await tester.pump();
    expect(find.bySemanticsLabel('Surah number must be between 1 and 114'),
        findsOneWidget);
    _expectConfirmDisabled(tester, 'Confirm');

    await tester.enterText(_editableWithin('Surah number'), '115');
    await tester.pump();
    expect(find.bySemanticsLabel('Surah number must be between 1 and 114'),
        findsOneWidget);

    await tester.enterText(_editableWithin('Surah number'), '2');
    await tester.enterText(_editableWithin('From ayah'), '0');
    await tester.pump();
    expect(
        find.bySemanticsLabel('Ayah numbers must be positive'), findsOneWidget);
    _expectConfirmDisabled(tester, 'Confirm');

    await tester.enterText(_editableWithin('From ayah'), '6');
    await tester.enterText(_editableWithin('To ayah'), '5');
    await tester.pump();
    expect(find.bySemanticsLabel('From ayah must not exceed to ayah'),
        findsOneWidget);
    _expectConfirmDisabled(tester, 'Confirm');
    semantics.dispose();
  });

  testWidgets('reset announces Arabic round validation feedback',
      (tester) async {
    final semantics = tester.ensureSemantics();
    final fixture =
        await _pumpManagerRoom(tester, direction: TextDirection.rtl);
    addTearDown(fixture.queue.dispose);

    await tester.tap(find.bySemanticsLabel(SessionUiLabels.resetQueue));
    await tester.pumpAndSettle();
    await tester.enterText(_editableWithin(SessionUiLabels.toAyah), '0');
    await tester.pump();

    expect(
      find.bySemanticsLabel('رقم الآية يجب أن يكون رقمًا موجبًا'),
      findsOneWidget,
    );
    _expectConfirmDisabled(tester, SessionUiLabels.confirm);
    semantics.dispose();
  });

  testWidgets('move dialog offers waiting students and enforces round bounds',
      (tester) async {
    final semantics = tester.ensureSemantics();
    final fixture = await _pumpManagerRoom(tester);
    addTearDown(fixture.queue.dispose);

    await tester.tap(find.bySemanticsLabel('Move student'));
    await tester.pumpAndSettle();
    final studentSemantics =
        tester.getSemantics(find.byType(DropdownButton<String>));
    expect(studentSemantics.getSemanticsData().hasAction(SemanticsAction.tap),
        isTrue);
    expect(find.bySemanticsLabel(RegExp(r'^Student')), findsOneWidget);
    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(DropdownMenuItem<String>),
        matching: find.text('Reciting student'),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byType(DropdownMenuItem<String>),
        matching: find.text('Waiting student'),
      ),
      findsAtLeastNWidgets(1),
    );
    await tester.tap(find.text('Waiting student').last);
    await tester.pump();

    await tester.enterText(_editableWithin('New position'), '0');
    await tester.pump();
    _expectConfirmDisabled(tester, 'Confirm');

    await tester.enterText(_editableWithin('New position'), '4');
    await tester.pump();
    _expectConfirmDisabled(tester, 'Confirm');

    await tester.enterText(_editableWithin('New position'), '3');
    await tester.pump();
    final confirm = find.descendant(
      of: find.bySemanticsLabel('Confirm'),
      matching: find.byType(FilledButton),
    );
    expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
    semantics.dispose();
  });

  testWidgets('completion dialog offers only contract grades, localized',
      (tester) async {
    final fixture = await _pumpManagerRoom(tester);
    addTearDown(fixture.queue.dispose);

    await tester.tap(find.bySemanticsLabel('Complete turn'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();

    expect(find.text('Acceptable'), findsWidgets);
    expect(find.text('Needs review'), findsWidgets);
    // Never the raw contract values (FR-028).
    expect(find.text('acceptable'), findsNothing);
    expect(find.text('needs_review'), findsNothing);
    expect(find.text('not_assessed'), findsNothing);
  });

  testWidgets('manager can review queue policy and cancel without changing it',
      (tester) async {
    final fixture = await _pumpManagerRoom(tester);
    addTearDown(fixture.queue.dispose);

    await tester.tap(find.bySemanticsLabel('Queue policy'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('Present at activation'), findsWidgets);
    expect(find.text('Approval required'), findsWidgets);
    final save = find.widgetWithText(FilledButton, 'Save');
    expect(tester.widget<FilledButton>(save).onPressed, isNull);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(fixture.queue.state.queue!.policy.optOut, 'approval_required');
  });

  testWidgets('manager policy edit updates the authoritative queue snapshot',
      (tester) async {
    final fixture = await _pumpManagerRoom(tester);
    addTearDown(fixture.queue.dispose);

    await tester.tap(find.bySemanticsLabel('Queue policy'));
    await tester.pumpAndSettle();
    final approvedValues = <String, List<String>>{
      'Population': ['present_at_activation', 'all_active_students'],
      'Finalization': ['mark_unfinished_skipped', 'preserve_last_state'],
      'OptOut': ['approval_required', 'auto_approve'],
      'Visibility': ['managers_and_student', 'all_participants'],
      'Correction': [
        'audited_any_time',
        'before_round_finalization',
        'immutable',
      ],
    };
    for (final (field, label, choices) in [
      (
        'Population',
        'All active students',
        ['Present at activation', 'All active students']
      ),
      (
        'Finalization',
        'Preserve last state',
        ['Skip unfinished turns', 'Preserve last state']
      ),
      ('OptOut', 'Auto approve', ['Approval required', 'Auto approve']),
      (
        'Visibility',
        'All participants',
        [
          'Teachers, supervisors and the graded student',
          'All participants',
        ]
      ),
      (
        'Correction',
        'Immutable',
        ['Audited any time', 'Before round finalization', 'Immutable']
      ),
    ]) {
      final control = find.byKey(Key('queuePolicy$field'));
      final dropdown = tester.widget<DropdownButton<String>>(
        find.descendant(
          of: control,
          matching: find.byType(DropdownButton<String>),
        ),
      );
      expect(dropdown.items!.map((item) => item.value), approvedValues[field]);
      await tester.ensureVisible(control);
      await tester.tap(control);
      await tester.pumpAndSettle();
      for (final choice in choices) {
        expect(find.text(choice), findsWidgets);
      }
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    final policy = fixture.queue.state.queue!.policy;
    expect(policy.population, 'all_active_students');
    expect(policy.unfinishedFinalization, 'preserve_last_state');
    expect(policy.optOut, 'auto_approve');
    expect(policy.gradeVisibility, 'all_participants');
    expect(policy.gradeCorrection, 'immutable');
    expect(fixture.queue.state.actionErrorMessage, isNull);
  });

  testWidgets('Arabic policy editor always keeps grades visible to the student',
      (tester) async {
    final fixture =
        await _pumpManagerRoom(tester, direction: TextDirection.rtl);
    addTearDown(fixture.queue.dispose);

    await tester.tap(find.bySemanticsLabel(SessionUiLabels.queuePolicy));
    await tester.pumpAndSettle();
    final control = find.byKey(const Key('queuePolicyVisibility'));
    await tester.ensureVisible(control);
    await tester.tap(control);
    await tester.pumpAndSettle();

    expect(find.text('ظهور التقييم والملاحظات'), findsWidgets);
    expect(find.text('المعلم والمشرف والطالب صاحب التقييم'), findsWidgets);
    expect(find.text('جميع المشاركين'), findsWidgets);
    expect(find.text('المديرون فقط'), findsNothing);
  });

  for (final (direction, openLabel, choiceLabel) in [
    (
      TextDirection.ltr,
      'Queue policy',
      'Teachers, supervisors and the graded student'
    ),
    (
      TextDirection.rtl,
      SessionUiLabels.queuePolicy,
      'المعلم والمشرف والطالب صاحب التقييم'
    ),
  ]) {
    testWidgets('small phones show the whole visibility choice ($direction)',
        (tester) async {
      final fixture = await _pumpManagerRoom(
        tester,
        direction: direction,
        surfaceSize: const Size(320, 640),
      );
      addTearDown(fixture.queue.dispose);
      await tester.ensureVisible(find.bySemanticsLabel(openLabel));
      await tester.tap(find.bySemanticsLabel(openLabel));
      await tester.pumpAndSettle();

      // find.text also matches clipped text, so compare the painted height
      // with the height the wrapped label needs.
      final label = tester.renderObject<RenderParagraph>(
        find.descendant(
          of: find.byKey(const Key('queuePolicyVisibility')),
          matching: find.text(choiceLabel),
        ),
      );
      expect(
        label.size.height,
        greaterThanOrEqualTo(label.getMinIntrinsicHeight(label.size.width)),
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('policy editor stays usable with an unlisted visibility value',
      (tester) async {
    final fixture = await _pumpManagerRoom(
      tester,
      surfaceSize: const Size(320, 900),
      visibilityPolicy: 'future_value',
    );
    addTearDown(fixture.queue.dispose);

    await tester.ensureVisible(find.bySemanticsLabel('Queue policy'));
    await tester.tap(find.bySemanticsLabel('Queue policy'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Choose'), findsOneWidget);

    // Editing another field must not overwrite the value this build lacks.
    await tester.tap(find.byKey(const Key('queuePolicyOptOut')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Auto approve').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final policy = fixture.queue.state.queue!.policy;
    expect(policy.optOut, 'auto_approve');
    expect(policy.gradeVisibility, 'future_value');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Arabic policy editor saves an approved choice', (tester) async {
    final fixture =
        await _pumpManagerRoom(tester, direction: TextDirection.rtl);
    addTearDown(fixture.queue.dispose);

    await tester.tap(find.bySemanticsLabel(SessionUiLabels.queuePolicy));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('queuePolicyOptOut')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('موافقة تلقائية').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();

    expect(fixture.queue.state.queue!.policy.optOut, 'auto_approve');
  });

  testWidgets('stale policy editor keeps the newer policy', (tester) async {
    final fixture = await _pumpManagerRoom(tester);
    addTearDown(fixture.queue.dispose);

    await tester.tap(find.bySemanticsLabel('Queue policy'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('queuePolicyOptOut')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Auto approve').last);
    await tester.pumpAndSettle();
    fixture.api.policyVersion = 2;
    fixture.api.queueVersion = 2;
    fixture.realtime.emit(QueueStateEvent(
      sessionId: _sessionId,
      eventId: 'newer-policy',
      queue: await fixture.api.getQueue(
        token: 'token',
        sessionId: 'backend-session',
        liveSessionId: _sessionId,
      ),
    ));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(fixture.queue.state.queue!.policy.optOut, 'approval_required');
    expect(fixture.queue.state.queue!.policy.version, 2);
    expect(find.text('Unable to update queue'), findsOneWidget);
  });

  testWidgets('rejected policy edit leaves the old policy visible',
      (tester) async {
    final fixture = await _pumpManagerRoom(tester);
    addTearDown(fixture.queue.dispose);
    fixture.api.rejectPolicy = true;

    await tester.tap(find.bySemanticsLabel('Queue policy'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('queuePolicyOptOut')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Auto approve').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(fixture.queue.state.queue!.policy.optOut, 'approval_required');
    expect(find.text('Unable to update queue'), findsOneWidget);
  });

  testWidgets('prepared queue reorder persists the full student order',
      (tester) async {
    final fixture = await _pumpManagerRoom(tester, prepared: true);
    addTearDown(fixture.queue.dispose);

    expect(find.text('No recitation round'), findsNothing);

    await tester.tap(find.bySemanticsLabel('Reorder queue'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Save'))
            .onPressed,
        isNull);
    expect(find.byTooltip('Move First student down to position 2'),
        findsOneWidget);
    await tester.tap(find.byKey(const Key('queueMoveDown-student-1')));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(fixture.queue.state.queue!.preorder.map((item) => item.studentId),
        ['student-2', 'student-1']);
    expect(fixture.queue.state.actionErrorMessage, isNull);
  });

  testWidgets('Arabic reorder can be cancelled without mutation',
      (tester) async {
    final fixture = await _pumpManagerRoom(tester,
        direction: TextDirection.rtl, prepared: true);
    addTearDown(fixture.queue.dispose);

    await tester.tap(find.bySemanticsLabel(SessionUiLabels.reorderQueue));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('queueMoveDown-student-1')));
    await tester.pump();
    await tester.tap(find.text(SessionUiLabels.cancel));
    await tester.pumpAndSettle();

    expect(fixture.api.preorderOrder, ['student-1', 'student-2']);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('rejected reorder keeps the server order and shows an error',
      (tester) async {
    final fixture = await _pumpManagerRoom(tester, prepared: true);
    addTearDown(fixture.queue.dispose);
    fixture.api.rejectReorder = true;

    await tester.tap(find.bySemanticsLabel('Reorder queue'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('queueMoveDown-student-1')));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(fixture.api.preorderOrder, ['student-1', 'student-2']);
    expect(fixture.queue.state.queue!.preorder.map((item) => item.studentId),
        ['student-1', 'student-2']);
    expect(fixture.queue.state.queue!.version, 2);
    expect(find.text('Unable to update queue'), findsOneWidget);
  });

  testWidgets('stale reorder dialog cannot overwrite a newer queue',
      (tester) async {
    final fixture = await _pumpManagerRoom(tester, prepared: true);
    addTearDown(fixture.queue.dispose);

    await tester.tap(find.bySemanticsLabel('Reorder queue'));
    await tester.pumpAndSettle();
    fixture.api.queueVersion = 2;
    fixture.realtime.emit(QueueStateEvent(
      sessionId: _sessionId,
      eventId: 'newer-queue',
      queue: await fixture.api.getQueue(
        token: 'token',
        sessionId: 'backend-session',
        liveSessionId: _sessionId,
      ),
    ));
    await tester.pump();
    await tester.tap(find.byKey(const Key('queueMoveDown-student-1')));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(fixture.api.preorderOrder, ['student-1', 'student-2']);
    expect(fixture.queue.state.queue!.version, 2);
    expect(find.text('Unable to update queue'), findsOneWidget);
  });

  testWidgets('active round does not offer full-list reorder', (tester) async {
    final fixture = await _pumpManagerRoom(tester);
    addTearDown(fixture.queue.dispose);

    final reorder = find.descendant(
      of: find.bySemanticsLabel('Reorder queue'),
      matching: find.byType(OutlinedButton),
    );
    expect(tester.widget<OutlinedButton>(reorder).onPressed, isNull);
  });

  testWidgets('student and ended rooms cannot edit queue policy',
      (tester) async {
    final student = await _pumpManagerRoom(tester, isManager: false);
    addTearDown(student.queue.dispose);
    expect(find.bySemanticsLabel('Queue policy'), findsNothing);

    final manager = await _pumpManagerRoom(tester);
    addTearDown(manager.queue.dispose);
    manager.realtime.emit(const SessionEndedEvent(sessionId: _sessionId));
    await tester.pump();
    final policy = find.descendant(
      of: find.bySemanticsLabel('Queue policy'),
      matching: find.byType(OutlinedButton),
    );
    if (policy.evaluate().isNotEmpty) {
      expect(tester.widget<OutlinedButton>(policy).onPressed, isNull);
    } else {
      expect(find.bySemanticsLabel('Queue policy'), findsNothing);
    }
  });

  testWidgets('student queue errors are announced in both directions',
      (tester) async {
    final semantics = tester.ensureSemantics();
    for (final direction in TextDirection.values) {
      final fixture = await _pumpManagerRoom(
        tester,
        isManager: false,
        direction: direction,
      );
      addTearDown(fixture.queue.dispose);
      await fixture.queue.requestOptOut();
      await tester.pump();

      final message = direction == TextDirection.rtl
          ? 'تعذر تأكيد تحديث قائمة التلاوة'
          : 'Could not confirm the queue update';
      expect(find.text(message), findsOneWidget);
      expect(tester.getSemantics(find.text(message)),
          matchesSemantics(label: message, isLiveRegion: true));
    }
    semantics.dispose();
  });

  testWidgets('reset dialog warns that current round progress is discarded',
      (tester) async {
    final fixture =
        await _pumpManagerRoom(tester, direction: TextDirection.rtl);
    addTearDown(fixture.queue.dispose);

    await tester.tap(find.bySemanticsLabel(SessionUiLabels.resetQueue));
    await tester.pumpAndSettle();

    expect(find.text(SessionUiLabels.resetConsequence), findsOneWidget);
  });

  testWidgets('end-session control stays available when the round finalizes',
      (tester) async {
    final semantics = tester.ensureSemantics();
    final fixture = await _pumpManagerRoom(tester);
    addTearDown(fixture.queue.dispose);
    expect(find.bySemanticsLabel('End session'), findsOneWidget);

    fixture.realtime.emit(QueueStateEvent(
      sessionId: _sessionId,
      eventId: 'finalized-state',
      queue: QueueState.fromJson({
        'session_id': _sessionId,
        'round_id': 'round-1',
        'round_number': 1,
        'round_type': 'revision',
        'lifecycle': 'finalized',
        'surah_id': 2,
        'from_ayah': 1,
        'to_ayah': 5,
        'grading_required': false,
        'selected_entry_id': null,
        'version': 2,
        'policy': const {
          'population': 'present_at_activation',
          'unfinished_finalization': 'mark_unfinished_skipped',
          'opt_out': 'approval_required',
          'grade_visibility': 'managers_and_student',
          'grade_correction': 'audited_any_time',
          'version': 1,
        },
        'preorder': const [],
        'entries': const [
          {
            'id': 'reciting-entry',
            'student_id': 'student-1',
            'student_name': 'Reciting student',
            'position': 1,
            'status': 'completed',
            'grade': 'good',
            'version': 2,
          },
        ],
      }),
    ));
    await tester.pump();
    await tester.pump();

    // The terminal queue state is rendered read-only...
    expect(find.text('Round finalized; grading is read-only'), findsOneWidget);
    // ...and the manager can still end the session.
    final endSession = find.widgetWithText(FilledButton, 'End session');
    expect(tester.widget<FilledButton>(endSession).onPressed, isNotNull);
    final policy = find.descendant(
      of: find.bySemanticsLabel('Queue policy'),
      matching: find.byType(OutlinedButton),
    );
    expect(tester.widget<OutlinedButton>(policy).onPressed, isNull);
    semantics.dispose();
  });

  testWidgets('manager queue room scrolls at a short viewport without overflow',
      (tester) async {
    final fixture = await _pumpManagerRoom(
      tester,
      surfaceSize: const Size(800, 600),
    );
    addTearDown(fixture.queue.dispose);

    expect(find.text('Recitation queue'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('round division picker', () {
    Finder division(int number) => find.byKey(Key('pickDivision-$number'));
    final picker = find.byKey(const Key('divisionPicker'));
    final search = find.byKey(const Key('pickerSearch'));

    Future<void> tap(WidgetTester tester, Finder target) async {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    Future<_ManagerRoomFixture> openPicker(
      WidgetTester tester,
      FakeProgressServer server, {
      TextDirection direction = TextDirection.rtl,
      Size surfaceSize = const Size(390, 844),
      double textScale = 1,
    }) async {
      final fixture = await _pumpManagerRoom(tester,
          direction: direction,
          surfaceSize: surfaceSize,
          textScale: textScale,
          server: server);
      addTearDown(fixture.queue.dispose);
      final rtl = direction == TextDirection.rtl;
      await tap(
          tester,
          find.bySemanticsLabel(
              rtl ? SessionUiLabels.prepareRound : 'Prepare round'));
      expect(server.requestsTo('/quran/divisions'), isEmpty,
          reason: 'the picker is optional');
      await tap(tester, find.byKey(const Key('roundDivisionPicker')));
      return fixture;
    }

    String fieldText(WidgetTester tester, String label) =>
        tester.widget<EditableText>(_editableWithin(label)).controller.text;

    testWidgets('one tap takes a whole Juz across its Surahs', (tester) async {
      final fixture = await openPicker(tester, FakeProgressServer());
      await tester.enterText(search, '30');
      await tester.pumpAndSettle();
      expect(division(1), findsNothing);
      expect(visibleText('جزء 30، عم'), findsOneWidget);
      expect(visibleText('النبأ 1 – الناس 6'), findsOneWidget);

      await tap(tester, division(30));

      expect(picker, findsNothing);
      expect(fieldText(tester, SessionUiLabels.surahNumber), '78');
      expect(fieldText(tester, SessionUiLabels.fromAyah), '1');
      expect(fieldText(tester, SessionUiLabels.endSurahNumber), '114');
      expect(fieldText(tester, SessionUiLabels.toAyah), '6');
      await tap(tester, find.bySemanticsLabel(SessionUiLabels.confirm));
      expect(fixture.api.preparedRanges,
          [(surahId: 78, fromAyah: 1, toSurahId: 114, toAyah: 6)]);
    });

    testWidgets('a division inside one Surah fills the round at once',
        (tester) async {
      await openPicker(tester, FakeProgressServer(),
          direction: TextDirection.ltr);
      await tap(tester, find.byKey(const Key('pickerLevel-rub')));
      expect(visibleText('Al-Baqarah 26–43'), findsOneWidget);
      await tap(tester, division(2));

      expect(picker, findsNothing);
      expect(fieldText(tester, 'Surah number'), '2');
      expect(fieldText(tester, 'From ayah'), '26');
      expect(fieldText(tester, 'To ayah'), '43');
    });

    testWidgets('a filled range can still be changed by hand', (tester) async {
      final fixture = await openPicker(tester, FakeProgressServer());
      await tap(tester, find.byKey(const Key('pickerLevel-rub')));
      await tap(tester, division(2));
      await tester.enterText(_editableWithin(SessionUiLabels.toAyah), '30');
      await tester.pump();
      await tap(tester, find.bySemanticsLabel(SessionUiLabels.confirm));

      expect(fixture.api.preparedRanges,
          [(surahId: 2, fromAyah: 26, toSurahId: 2, toAyah: 30)]);
    });

    testWidgets('manual entry works when divisions fail to load',
        (tester) async {
      var works = false;
      final server = FakeProgressServer();
      server.onRequest =
          (_) => works ? null : throw Exception('connection lost');
      final fixture = await openPicker(tester, server);
      expect(find.text('لا يوجد اتصال'), findsOneWidget);
      expect(find.text('يمكنك كتابة السورة والآيات بنفسك.'), findsOneWidget);

      works = true;
      await tap(tester, find.byKey(const Key('progressRetry')));
      expect(division(1), findsOneWidget);
      expect(find.text('يمكنك كتابة السورة والآيات بنفسك.'), findsNothing);

      await tap(tester, find.byKey(const Key('divisionPickerClose')));
      expect(fieldText(tester, SessionUiLabels.surahNumber), '1',
          reason: 'closing without a choice changes nothing');
      await tester.enterText(
          _editableWithin(SessionUiLabels.surahNumber), '67');
      await tester.enterText(_editableWithin(SessionUiLabels.toAyah), '30');
      await tester.pump();
      await tap(tester, find.bySemanticsLabel(SessionUiLabels.confirm));
      expect(fixture.api.preparedRanges,
          [(surahId: 67, fromAyah: 1, toSurahId: 67, toAyah: 30)]);
    });

    testWidgets('a server without division boundaries yet counts as a failure',
        (tester) async {
      var hasBoundaries = false;
      final server = FakeProgressServer();
      server.onRequest = (_) => hasBoundaries
          ? null
          : <String, dynamic>{'juz_names': <Object>[], 'segments': <Object>[]};
      await openPicker(tester, server);
      expect(find.text('تعذر تحميل البيانات'), findsOneWidget);
      expect(find.text('يمكنك كتابة السورة والآيات بنفسك.'), findsOneWidget);

      hasBoundaries = true;
      await tap(tester, find.byKey(const Key('progressRetry')));
      expect(division(1), findsOneWidget);
    });

    testWidgets('loaded divisions open again without a connection',
        (tester) async {
      var online = true;
      final server = FakeProgressServer();
      server.onRequest =
          (_) => online ? null : throw Exception('connection lost');
      await openPicker(tester, server);
      await tap(tester, find.byKey(const Key('divisionPickerClose')));
      online = false;
      await tap(tester, find.byKey(const Key('roundDivisionPicker')));

      expect(division(1), findsOneWidget);
    });

    for (final direction in TextDirection.values) {
      testWidgets('fits a small phone at 200% text (${direction.name})',
          (tester) async {
        // The test font is much wider than the app's.
        for (final font in ['Cairo', 'Poppins']) {
          await (FontLoader(font)
                ..addFont(rootBundle.load('assets/fonts/$font-Regular.ttf'))
                ..addFont(rootBundle.load('assets/fonts/$font-Bold.ttf')))
              .load();
        }
        await openPicker(tester, FakeProgressServer(),
            direction: direction,
            surfaceSize: const Size(320, 640),
            textScale: 2);
        expect(tester.takeException(), isNull);
        await tester.scrollUntilVisible(division(30), 100,
            scrollable: find
                .descendant(of: picker, matching: find.byType(Scrollable))
                .first);
        await tap(tester, division(30));

        expect(tester.takeException(), isNull);
        expect(picker, findsNothing);
      });
    }
  });

  group('round range across Surahs', () {
    const rtl = TextDirection.rtl;
    String fieldText(WidgetTester tester, String label) =>
        tester.widget<EditableText>(_editableWithin(label)).controller.text;

    Future<_ManagerRoomFixture> openForm(WidgetTester tester,
        {TextDirection direction = rtl}) async {
      final fixture = await _pumpManagerRoom(tester, direction: direction);
      addTearDown(fixture.queue.dispose);
      await tester.tap(find.bySemanticsLabel(
          direction == rtl ? SessionUiLabels.prepareRound : 'Prepare round'));
      await tester.pumpAndSettle();
      return fixture;
    }

    testWidgets('a Surah number is enough for one whole Surah', (tester) async {
      final fixture = await openForm(tester);
      await tester.enterText(
          _editableWithin(SessionUiLabels.surahNumber), '78');
      await tester.pump();

      expect(find.text('النبأ'), findsNWidgets(2));
      await tester.tap(find.bySemanticsLabel(SessionUiLabels.confirm));
      await tester.pumpAndSettle();
      expect(fixture.api.preparedRanges,
          [(surahId: 78, fromAyah: 1, toSurahId: 78, toAyah: 40)]);
    });

    testWidgets('both ends can be typed in different Surahs', (tester) async {
      final fixture = await openForm(tester);
      await tester.enterText(
          _editableWithin(SessionUiLabels.surahNumber), '78');
      await tester.enterText(_editableWithin(SessionUiLabels.fromAyah), '30');
      await tester.enterText(
          _editableWithin(SessionUiLabels.endSurahNumber), '79');
      await tester.pump();
      expect(fieldText(tester, SessionUiLabels.toAyah), '46',
          reason: 'the end Surah is taken to its last Ayah');
      await tester.enterText(_editableWithin(SessionUiLabels.toAyah), '20');
      await tester.pump();
      await tester.tap(find.bySemanticsLabel(SessionUiLabels.confirm));
      await tester.pumpAndSettle();

      expect(fixture.api.preparedRanges,
          [(surahId: 78, fromAyah: 30, toSurahId: 79, toAyah: 20)]);
    });

    testWidgets('a typed end stays when only the start Surah changes',
        (tester) async {
      await openForm(tester);
      Future<void> type(String label, String text) async {
        await tester.enterText(_editableWithin(label), text);
        await tester.pump();
      }

      await type(SessionUiLabels.surahNumber, '78');
      await type(SessionUiLabels.fromAyah, '5');
      await type(SessionUiLabels.endSurahNumber, '79');
      await type(SessionUiLabels.toAyah, '20');
      for (final start in ['79', '77']) {
        await type(SessionUiLabels.surahNumber, start);
        expect(fieldText(tester, SessionUiLabels.fromAyah), '5');
        expect(fieldText(tester, SessionUiLabels.endSurahNumber), '79');
        expect(fieldText(tester, SessionUiLabels.toAyah), '20');
      }
    });

    testWidgets('filling the other fields keeps the cursor where it was',
        (tester) async {
      await openForm(tester);
      await tester.enterText(_editableWithin(SessionUiLabels.surahNumber), '٧');
      await tester.pump();

      final surah = tester
          .widget<EditableText>(_editableWithin(SessionUiLabels.surahNumber))
          .controller;
      expect(surah.text, '7');
      expect(surah.selection, const TextSelection.collapsed(offset: 1));
    });

    testWidgets('Arabic digits are accepted', (tester) async {
      final fixture = await openForm(tester);
      await tester.enterText(
          _editableWithin(SessionUiLabels.surahNumber), '٧٨');
      await tester.enterText(_editableWithin(SessionUiLabels.toAyah), '٢٠');
      await tester.pump();
      expect(fieldText(tester, SessionUiLabels.toAyah), '20');
      await tester.tap(find.bySemanticsLabel(SessionUiLabels.confirm));
      await tester.pumpAndSettle();

      expect(fixture.api.preparedRanges,
          [(surahId: 78, fromAyah: 1, toSurahId: 78, toAyah: 20)]);
    });

    testWidgets('explains a range that cannot exist', (tester) async {
      await openForm(tester, direction: TextDirection.ltr);
      await tester.enterText(_editableWithin('Surah number'), '78');
      await tester.enterText(_editableWithin('To ayah'), '41');
      await tester.pump();
      expect(find.bySemanticsLabel('An-Naba has 40 ayahs'), findsOneWidget);
      _expectConfirmDisabled(tester, 'Confirm');

      await tester.enterText(_editableWithin('End surah number'), '77');
      await tester.pump();
      expect(
          find.bySemanticsLabel('The end surah must not come before the start'),
          findsOneWidget);
      _expectConfirmDisabled(tester, 'Confirm');
    });

    testWidgets('a reset starts from the long range of the round',
        (tester) async {
      final fixture =
          await _pumpManagerRoom(tester, direction: rtl, longRound: true);
      addTearDown(fixture.queue.dispose);
      await tester.tap(find.bySemanticsLabel(SessionUiLabels.resetQueue));
      await tester.pumpAndSettle();

      expect(fieldText(tester, SessionUiLabels.surahNumber), '78');
      expect(fieldText(tester, SessionUiLabels.endSurahNumber), '114');
    });
  });

  group('recited range in the completion dialog', () {
    Future<_ManagerRoomFixture> openCompletion(WidgetTester tester) async {
      final fixture = await _pumpManagerRoom(tester,
          direction: TextDirection.rtl, longRound: true);
      addTearDown(fixture.queue.dispose);
      await tester.tap(find.bySemanticsLabel('تسجيل الإتمام'));
      await tester.pumpAndSettle();
      return fixture;
    }

    Finder inDialog(Finder finder) =>
        find.descendant(of: find.byType(AlertDialog), matching: finder);
    Future<void> save(WidgetTester tester) async {
      await tester.tap(inDialog(find.text('حفظ')));
      await tester.pumpAndSettle();
    }

    testWidgets('finishing the round sends no range', (tester) async {
      final fixture = await openCompletion(tester);
      expect(inDialog(visibleText('النبأ 1 – الناس 6')), findsOneWidget);
      await save(tester);

      expect(fixture.api.completions, [(recited: null, notes: null)]);
    });

    testWidgets('a student who stopped early gets the shorter range',
        (tester) async {
      final fixture = await openCompletion(tester);
      await tester.tap(inDialog(find.byKey(const Key('recitedRangeEdit'))));
      await tester.pumpAndSettle();
      await tester.enterText(
          inDialog(_editableWithin(SessionUiLabels.endSurahNumber)), '79');
      await tester.enterText(
          inDialog(_editableWithin(SessionUiLabels.toAyah)), '20');
      await tester.pump();
      await save(tester);

      expect(fixture.api.completions.single.recited,
          (surahId: 78, fromAyah: 1, toSurahId: 79, toAyah: 20));
    });

    testWidgets('changing the recited start never moves the recited end',
        (tester) async {
      final fixture = await openCompletion(tester);
      await tester.tap(inDialog(find.byKey(const Key('recitedRangeEdit'))));
      await tester.pumpAndSettle();
      Future<void> type(String label, String text) async {
        await tester.enterText(inDialog(_editableWithin(label)), text);
        await tester.pump();
      }

      await type(SessionUiLabels.endSurahNumber, '78');
      await type(SessionUiLabels.toAyah, '20');
      await type(SessionUiLabels.surahNumber, '79');
      expect(inDialog(find.bySemanticsLabel(SessionUiLabels.invalidSurahOrder)),
          findsOneWidget);
      final button = inDialog(find.widgetWithText(FilledButton, 'حفظ'));
      expect(tester.widget<FilledButton>(button).onPressed, isNull);

      await type(SessionUiLabels.surahNumber, '77');
      await save(tester);
      expect(fixture.api.completions.single.recited,
          (surahId: 77, fromAyah: 1, toSurahId: 78, toAyah: 20));
    });

    testWidgets('the keyboard can close while the dialog closes',
        (tester) async {
      tester.view.viewInsets = const FakeViewPadding(bottom: 900);
      addTearDown(tester.view.resetViewInsets);
      await openCompletion(tester);
      await tester.tap(inDialog(find.text('إلغاء')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('an impossible range cannot be saved', (tester) async {
      await openCompletion(tester);
      await tester.tap(inDialog(find.byKey(const Key('recitedRangeEdit'))));
      await tester.pumpAndSettle();
      await tester.enterText(
          inDialog(_editableWithin(SessionUiLabels.toAyah)), '7');
      await tester.pump();

      final button = inDialog(find.widgetWithText(FilledButton, 'حفظ'));
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
    });

    testWidgets('correcting a grade does not offer the range', (tester) async {
      final fixture = await _pumpManagerRoom(tester,
          direction: TextDirection.rtl, longRound: true, completed: true);
      addTearDown(fixture.queue.dispose);
      await tester.tap(find.byTooltip('تصحيح التقييم'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(inDialog(find.byKey(const Key('recitedRangeEdit'))), findsNothing);
    });
  });

  group('microphone inside room dialogs', () {
    for (final size in const [Size(320, 568), Size(568, 320)]) {
      testWidgets('it stays in reach over the keyboard at $size',
          (tester) async {
        final fixture = await _pumpManagerRoom(tester,
            direction: TextDirection.ltr,
            surfaceSize: size,
            textScale: 2,
            longRound: true,
            server: FakeProgressServer());
        addTearDown(fixture.queue.dispose);
        await fixture.room.openMicrophone();
        await tester.pumpAndSettle();
        final reset = find.bySemanticsLabel('Reset round');
        await tester.ensureVisible(reset);
        await tester.pumpAndSettle();
        await tester.tap(reset);
        await tester.pumpAndSettle();
        tester.view.viewInsets = FakeViewPadding(
            bottom: size.height * 0.45 * tester.view.devicePixelRatio);
        addTearDown(tester.view.resetViewInsets);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
            find
                .descendant(
                    of: find.byType(AlertDialog),
                    matching: find.byKey(const Key('sessionRoomMicrophone')))
                .hitTestable(),
            findsOneWidget);

        // Saving stays possible with the keyboard open.
        final confirm = find.text('Confirm');
        await tester.ensureVisible(confirm);
        await tester.pumpAndSettle();
        await tester.tap(confirm);
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
      });
    }
    final microphone = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byKey(const Key('sessionRoomMicrophone')));

    for (final (name, label) in [
      ('round form', SessionUiLabels.prepareRound),
      ('completion form', 'تسجيل الإتمام'),
      ('policy form', SessionUiLabels.queuePolicy),
    ]) {
      testWidgets('the $name shows and controls the real state',
          (tester) async {
        final fixture =
            await _pumpManagerRoom(tester, direction: TextDirection.rtl);
        addTearDown(fixture.queue.dispose);
        await fixture.room.openMicrophone();
        await tester.pump();
        await tester.tap(find.bySemanticsLabel(label));
        await tester.pumpAndSettle();
        expect(
            find.descendant(
                of: microphone, matching: find.text('إغلاق الميكروفون')),
            findsOneWidget);

        await tester.tap(microphone);
        await tester.pumpAndSettle();

        expect(fixture.room.state.isMicrophoneOn, isFalse);
        expect(
            find.descendant(
                of: microphone, matching: find.text('فتح الميكروفون')),
            findsOneWidget);
        expect(find.byType(AlertDialog), findsOneWidget);
      });
    }

    testWidgets('the division picker shows it too', (tester) async {
      final fixture = await _pumpManagerRoom(tester,
          direction: TextDirection.rtl, server: FakeProgressServer());
      addTearDown(fixture.queue.dispose);
      await fixture.room.openMicrophone();
      await tester.tap(find.bySemanticsLabel(SessionUiLabels.prepareRound));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('roundDivisionPicker')));
      await tester.pumpAndSettle();

      expect(
          find.descendant(
              of: find.byKey(const Key('divisionPicker')),
              matching: find.text('إغلاق الميكروفون')),
          findsOneWidget);
    });
  });
}

Finder _editableWithin(String label) => find.descendant(
      of: find.bySemanticsLabel(label),
      matching: find.byType(EditableText),
    );

void _expectConfirmDisabled(WidgetTester tester, String label) {
  final confirm = find.descendant(
    of: find.bySemanticsLabel(label),
    matching: find.byType(FilledButton),
  );
  expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
}

Future<_ManagerRoomFixture> _pumpManagerRoom(
  WidgetTester tester, {
  TextDirection direction = TextDirection.ltr,
  Size surfaceSize = const Size(1000, 1000),
  bool prepared = false,
  bool isManager = true,
  bool longRound = false,
  bool completed = false,
  String visibilityPolicy = 'managers_and_student',
  double textScale = 1,
  FakeProgressServer? server,
}) async {
  await tester.binding.setSurfaceSize(surfaceSize);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final realtime = _EmptyRealtimeClient();
  final api = _DialogQueueApi(prepared: prepared)
    ..longRound = longRound
    ..completed = completed
    ..visibilityPolicy = visibilityPolicy;
  final queue = QueueController(
    api,
    () async => (token: 'token', sessionId: 'backend-session'),
    realtime: realtime,
    isManager: isManager,
  );
  final room = SessionRoomController(
    _DialogSessionApi(isModerator: isManager),
    () async => (token: 'token', sessionId: 'backend-session'),
    _NoopMediaSession(),
    realtime: realtime,
    isModerator: isManager,
    queue: queue,
    microphonePermission: FakeMicrophonePermission(),
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sessionRoomControllerProvider(_sessionId).overrideWith((_) => room),
        if (server != null) ...[
          dioProvider.overrideWithValue(server.dio),
          authControllerProvider.overrideWith((_) => ProgressTestAuth()),
          progressCredentialsProvider.overrideWithValue(
              () async => (token: 'token', sessionId: 'backend-session')),
        ],
      ],
      child: MaterialApp(
        theme: server == null ? null : halaqatyLightTheme(),
        // Above the navigator, as in the app, so dialogs follow it too.
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: Directionality(textDirection: direction, child: child!),
        ),
        home: const SessionRoomScreen(sessionId: _sessionId),
      ),
    ),
  );
  await room.join(_sessionId);
  await tester.pump();
  return _ManagerRoomFixture(room, queue, realtime, api);
}

class _ManagerRoomFixture {
  const _ManagerRoomFixture(this.room, this.queue, this.realtime, this.api);

  final SessionRoomController room;
  final QueueController queue;
  final _EmptyRealtimeClient realtime;
  final _DialogQueueApi api;
}

class _DialogQueueApi extends QueueApiClient {
  _DialogQueueApi({this.prepared = false}) : super(Dio());

  final bool prepared;
  List<String> preorderOrder = ['student-1', 'student-2'];
  bool rejectReorder = false;
  bool rejectPolicy = false;
  int queueVersion = 1;
  int policyVersion = 1;
  bool longRound = false;
  bool completed = false;
  final preparedRanges = <RecitationRange>[];
  final completions = <({RecitationRange? recited, String? notes})>[];

  @override
  Future<QueueState> completeEntry({
    required String token,
    required String sessionId,
    required String liveSessionId,
    required String entryId,
    required int expectedEntryVersion,
    String? grade,
    String? notes,
    RecitationRange? recitedRange,
    String? idempotencyKey,
  }) {
    completions.add((recited: recitedRange, notes: notes));
    return getQueue(
        token: token, sessionId: sessionId, liveSessionId: liveSessionId);
  }

  @override
  Future<QueueState> prepareRound({
    required String token,
    required String sessionId,
    required String liveSessionId,
    required String roundType,
    required RecitationRange range,
    required bool gradingRequired,
    List<String>? studentOrder,
    String? idempotencyKey,
  }) {
    preparedRanges.add(range);
    return getQueue(
        token: token, sessionId: sessionId, liveSessionId: liveSessionId);
  }

  @override
  Future<OptOutResult> optOut({
    required String token,
    required String sessionId,
    required String liveSessionId,
    String? idempotencyKey,
  }) async =>
      throw StateError('request outcome unknown');

  @override
  Future<QueueState> reorder({
    required String token,
    required String sessionId,
    required String liveSessionId,
    required List<String> orderedIds,
    required int expectedVersion,
    String? idempotencyKey,
  }) async {
    if (rejectReorder || expectedVersion != queueVersion) {
      queueVersion = 2;
      throw const QueueApiException(
        statusCode: 409,
        code: 'QUEUE_VERSION_CONFLICT',
        message: 'Queue changed on server',
      );
    }
    preorderOrder = List.of(orderedIds);
    return getQueue(
      token: token,
      sessionId: sessionId,
      liveSessionId: liveSessionId,
    );
  }

  String populationPolicy = 'present_at_activation';
  String finalizationPolicy = 'mark_unfinished_skipped';
  String optOutPolicy = 'approval_required';
  String visibilityPolicy = 'managers_and_student';
  String correctionPolicy = 'audited_any_time';

  @override
  Future<QueuePolicy> updatePolicy({
    required String token,
    required String sessionId,
    required String liveSessionId,
    required int expectedVersion,
    String? population,
    String? unfinishedFinalization,
    String? optOut,
    String? gradeVisibility,
    String? gradeCorrection,
    String? idempotencyKey,
  }) async {
    if (rejectPolicy) {
      throw const QueueApiException(
        statusCode: 422,
        code: 'QUEUE_POLICY_INVALID',
        message: 'Policy rejected on server',
      );
    }
    if (expectedVersion != policyVersion) {
      throw const QueueApiException(
        statusCode: 409,
        code: 'QUEUE_POLICY_VERSION_CONFLICT',
        message: 'Policy changed on server',
      );
    }
    populationPolicy = population ?? populationPolicy;
    finalizationPolicy = unfinishedFinalization ?? finalizationPolicy;
    optOutPolicy = optOut ?? optOutPolicy;
    visibilityPolicy = gradeVisibility ?? visibilityPolicy;
    correctionPolicy = gradeCorrection ?? correctionPolicy;
    policyVersion++;
    return QueuePolicy.fromJson({
      'population': populationPolicy,
      'unfinished_finalization': finalizationPolicy,
      'opt_out': optOutPolicy,
      'grade_visibility': visibilityPolicy,
      'grade_correction': correctionPolicy,
      'version': policyVersion,
    });
  }

  @override
  Future<QueueState> getQueue({
    required String token,
    required String sessionId,
    required String liveSessionId,
  }) async =>
      QueueState.fromJson({
        'session_id': liveSessionId,
        'round_id': 'round-1',
        'round_number': 1,
        'round_type': 'revision',
        'lifecycle': prepared ? 'prepared' : 'active',
        'surah_id': longRound ? 78 : 2,
        'from_ayah': 1,
        'to_ayah': longRound ? 6 : 5,
        if (longRound) 'to_surah_id': 114,
        'grading_required': false,
        'selected_entry_id': prepared ? null : 'reciting-entry',
        'version': queueVersion,
        'policy': {
          'population': populationPolicy,
          'unfinished_finalization': finalizationPolicy,
          'opt_out': optOutPolicy,
          'grade_visibility': visibilityPolicy,
          'grade_correction': correctionPolicy,
          'version': policyVersion,
        },
        'preorder': prepared
            ? [
                for (var index = 0; index < preorderOrder.length; index++)
                  {
                    'student_id': preorderOrder[index],
                    'student_name': preorderOrder[index] == 'student-1'
                        ? 'First student'
                        : 'Second student',
                    'position': index + 1,
                  },
              ]
            : const [],
        'entries': prepared
            ? const []
            : [
                {
                  'id': 'reciting-entry',
                  'student_id': 'student-1',
                  'student_name': 'Reciting student',
                  'position': 1,
                  'status': completed ? 'completed' : 'reciting',
                  if (completed) 'grade': 'good',
                  'version': 1,
                },
                const {
                  'id': 'waiting-entry',
                  'student_id': 'student-2',
                  'student_name': 'Waiting student',
                  'position': 2,
                  'status': 'waiting',
                  'version': 1,
                },
                const {
                  'id': 'skipped-entry',
                  'student_id': 'student-3',
                  'student_name': 'Skipped student',
                  'position': 3,
                  'status': 'skipped',
                  'version': 1,
                },
              ],
      });
}

class _DialogSessionApi extends SessionApiClient {
  _DialogSessionApi({this.isModerator = true}) : super(Dio());

  final bool isModerator;

  @override
  Future<SessionConnection> join({
    required String token,
    required String sessionId,
    required String liveSessionId,
  }) async =>
      SessionConnection(
        session: const SessionModel(
          id: _sessionId,
          circleId: 'circle-1',
          status: 'active',
          mediaMode: 'audio',
          participantCount: 3,
          isLocked: false,
        ),
        mediaConnection: MediaConnection(
          endpoint: 'wss://media.example',
          credential: 'manager-credential',
          expiresAt: DateTime.utc(2026, 9, 1),
        ),
        isModerator: isModerator,
      );

  @override
  Future<List<SessionParticipant>> participants({
    required String token,
    required String sessionId,
    required String liveSessionId,
  }) async =>
      const [];
}

class _NoopMediaSession implements MediaSession {
  @override
  final ValueNotifier<bool> microphoneEnabled = ValueNotifier(false);

  @override
  final ValueNotifier<bool> connected = ValueNotifier(false);

  @override
  Future<void> connect(MediaConnection connection) async =>
      connected.value = true;

  @override
  Future<void> disconnect() async {}

  @override
  Future<void> setMicrophoneEnabled(bool enabled) async =>
      microphoneEnabled.value = enabled;
}

class _EmptyRealtimeClient implements RealtimeSessionClient {
  final StreamController<RealtimeSessionEvent> _events =
      StreamController<RealtimeSessionEvent>.broadcast();

  void emit(RealtimeSessionEvent event) => _events.add(event);

  @override
  Future<void> dispose() => _events.close();

  @override
  Future<void> lowerHand(String liveSessionId) async {}

  @override
  Future<void> raiseHand(String liveSessionId) async {}

  @override
  Stream<RealtimeSessionEvent> sessionEvents(
    String liveSessionId, {
    required String token,
    required String backendSessionId,
  }) =>
      _events.stream;
}
