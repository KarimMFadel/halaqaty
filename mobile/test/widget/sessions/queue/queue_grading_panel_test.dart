import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/features/sessions/data/queue_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/queue/queue_grading_panel.dart';

import '../../../helpers/floating_menu.dart';

void main() {
  testWidgets('a screen reader hears each grade on its own button',
      (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: GradeChoices(selected: 'good', onSelected: (_) {}),
      ),
    ));
    for (final (label, selected) in [('Good', true), ('Excellent', false)]) {
      expect(
          tester.getSemantics(find.text(label)),
          isSemantics(
              label: label,
              isButton: true,
              hasTapAction: true,
              isSelected: selected));
    }
    semantics.dispose();
  });

  testWidgets('shows Arabic grading controls and submits a grade with a note',
      (tester) async {
    final calls = <String>[];
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(_panel(
      direction: TextDirection.rtl,
      onComplete: (grade, note) => calls.add('$grade:$note'),
      onCorrect: (grade, note, clear) {},
    ));

    expect(find.bySemanticsLabel('تقييم التلاوة: Maryam'), findsOneWidget);
    expect(find.bySemanticsLabel('ممتاز'), findsOneWidget);
    expect(find.bySemanticsLabel('ملاحظة للطالب (اختياري)'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('جيد'));
    await tester.enterText(
        find.bySemanticsLabel('ملاحظة للطالب (اختياري)'), 'أحسنت');
    await tester.tap(find.bySemanticsLabel('حفظ التقييم'));

    expect(calls, ['good:أحسنت']);
    semantics.dispose();
  });

  testWidgets(
      'shows LTR correction controls and preserves the terminal read-only state',
      (tester) async {
    final corrections = <String>[];
    await tester.pumpWidget(_panel(
      direction: TextDirection.ltr,
      lifecycle: 'active',
      entryStatus: 'completed',
      onComplete: (_, __) {},
      onCorrect: (grade, note, clear) => corrections.add('$grade:$note:$clear'),
    ));

    expect(find.bySemanticsLabel('Correct grade or note'), findsOneWidget);
    expect(find.text('Current grade: Good'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Excellent'));
    await tester.tap(find.bySemanticsLabel('Save correction'));
    expect(corrections, ['excellent:null:false']);

    await tester.pumpWidget(_panel(
      direction: TextDirection.ltr,
      lifecycle: 'finalized',
      entryStatus: 'completed',
      onComplete: (_, __) {},
      onCorrect: (_, __, ___) {},
    ));
    expect(find.text('Round finalized; grading is read-only'), findsOneWidget);
    expect(find.bySemanticsLabel('Save correction'), findsNothing);
  });

  testWidgets('completion keeps the round range unless the teacher changes it',
      (tester) async {
    final recited = <RecitationRange?>[];
    await tester.pumpWidget(_panel(
      direction: TextDirection.ltr,
      onComplete: (_, __) {},
      onRecited: recited.add,
      onCorrect: (_, __, ___) {},
    ));
    Future<void> save() async {
      await tester.ensureVisible(find.bySemanticsLabel('Save grade'));
      await tester.tap(find.bySemanticsLabel('Save grade'));
    }

    await tester.tap(find.bySemanticsLabel('Good'));
    await tester.pump();
    await save();
    expect(recited, [null]);

    await tester.tap(find.byKey(const Key('recitedRangeEdit')));
    await tester.pumpAndSettle();
    await tester.tap(menuField('To Surah'));
    await tester.pumpAndSettle();
    await chooseInOpenMenu(tester, '79. An-Naziat');
    await save();
    expect(recited, hasLength(1), reason: 'the last Ayah is not chosen yet');
    await chooseInMenu(tester, 'To Ayah', '20');
    await save();
    expect(recited.last, (surahId: 78, fromAyah: 1, toSurahId: 79, toAyah: 20));

    await chooseInMenu(tester, 'From Surah', '79. An-Naziat');
    await save();
    expect(recited.last, (surahId: 79, fromAyah: 1, toSurahId: 79, toAyah: 20),
        reason: 'a new start leaves the recited end alone');
  });

  testWidgets('correction does not offer the recited range', (tester) async {
    await tester.pumpWidget(_panel(
      direction: TextDirection.ltr,
      entryStatus: 'completed',
      onComplete: (_, __) {},
      onCorrect: (_, __, ___) {},
    ));
    expect(find.byKey(const Key('recitedRangeEdit')), findsNothing);
  });

  for (final (status, button) in [
    ('reciting', 'Save grade'),
    ('completed', 'Save correction'),
  ]) {
    testWidgets('$button closes the keyboard', (tester) async {
      await tester.pumpWidget(_panel(
        direction: TextDirection.ltr,
        entryStatus: status,
        gradingRequired: false,
        onComplete: (_, __) {},
        onCorrect: (_, __, ___) {},
      ));
      await tester.enterText(find.byType(TextField), 'A note');
      await tester.pump();
      expect(tester.testTextInput.isVisible, isTrue);

      await tester.ensureVisible(find.text(button));
      await tester.tap(find.text(button));
      await tester.pump();

      expect(tester.testTextInput.isVisible, isFalse);
    });
  }

  testWidgets('correction allows a note without a grade', (tester) async {
    final corrections = <String>[];
    await tester.pumpWidget(_panel(
      direction: TextDirection.ltr,
      entryStatus: 'completed',
      entryGrade: null,
      gradingRequired: false,
      onComplete: (_, __) {},
      onCorrect: (grade, note, clear) => corrections.add('$grade:$note:$clear'),
    ));

    await tester.enterText(
        find.bySemanticsLabel('Note for the student (optional)'),
        'Needs another listen');
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Save correction'));

    expect(corrections, ['null:Needs another listen:false']);
  });

  testWidgets('correction sends explicit note clearing', (tester) async {
    final corrections = <String>[];
    await tester.pumpWidget(_panel(
      direction: TextDirection.ltr,
      entryStatus: 'completed',
      entryNotes: 'Old note',
      onComplete: (_, __) {},
      onCorrect: (grade, note, clear) => corrections.add('$grade:$note:$clear'),
    ));

    await tester.enterText(
        find.bySemanticsLabel('Note for the student (optional)'), '');
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Save correction'));

    expect(corrections, ['good:null:true']);
  });

  testWidgets('marks the selected grade with a filled treatment',
      (tester) async {
    await tester.pumpWidget(_panel(
      direction: TextDirection.ltr,
      onComplete: (_, __) {},
      onCorrect: (_, __, ___) {},
    ));

    // Completion flow copy is grade-appropriate (not "Save correction").
    expect(find.bySemanticsLabel('Save grade'), findsOneWidget);
    expect(find.bySemanticsLabel('Save correction'), findsNothing);

    // Grades start as outlined options...
    expect(
      find.widgetWithText(OutlinedButton, 'Excellent'),
      findsOneWidget,
    );

    await tester.tap(find.bySemanticsLabel('Excellent'));
    await tester.pump();

    // ...and the selected grade becomes solid primary, not a tonal fill.
    final selected = find.widgetWithText(FilledButton, 'Excellent');
    final fill = tester.widget<Material>(
        find.descendant(of: selected, matching: find.byType(Material)).first);
    expect(fill.color, Theme.of(tester.element(selected)).colorScheme.primary);
    expect(
      find.widgetWithText(OutlinedButton, 'Good'),
      findsOneWidget,
    );
  });

  testWidgets('caps the teacher note at 500 characters', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(_panel(
      direction: TextDirection.rtl,
      onComplete: (_, __) {},
      onCorrect: (_, __, ___) {},
    ));

    await tester.enterText(
        find.bySemanticsLabel('ملاحظة للطالب (اختياري)'), 'م' * 501);
    await tester.pump();

    final notes =
        tester.widget<EditableText>(find.byType(EditableText)).controller;
    expect(notes.text.length, 500);
    expect(find.text('500/500'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets(
      'renders only the grade fields the payload carries '
      '(visibility-filtered)', (tester) async {
    final semantics = tester.ensureSemantics();
    // Redacted payload (e.g. the default projection of another student):
    // correction controls render with no current-grade or note line.
    await tester.pumpWidget(_panel(
      direction: TextDirection.ltr,
      entryStatus: 'completed',
      entryGrade: null,
      entryNotes: null,
      onComplete: (_, __) {},
      onCorrect: (_, __, ___) {},
    ));

    expect(find.bySemanticsLabel('Correct grade or note'), findsOneWidget);
    expect(find.textContaining('Current grade'), findsNothing);
    expect(find.textContaining('Current teacher note'), findsNothing);

    // A full payload shows the current grade and note (Arabic rendering).
    await tester.pumpWidget(_panel(
      direction: TextDirection.rtl,
      entryStatus: 'completed',
      entryGrade: 'good',
      entryNotes: 'أحسنت',
      onComplete: (_, __) {},
      onCorrect: (_, __, ___) {},
    ));

    expect(find.text('التقييم الحالي: جيد'), findsOneWidget);
    expect(find.text('ملاحظة المعلم الحالية: أحسنت'), findsOneWidget);
    semantics.dispose();
  });
}

Widget _panel({
  void Function(RecitationRange? recited)? onRecited,
  required TextDirection direction,
  required void Function(String? grade, String? notes) onComplete,
  required void Function(String? grade, String? notes, bool clearNotes)
      onCorrect,
  String lifecycle = 'active',
  String entryStatus = 'reciting',
  String? entryGrade = 'good',
  String? entryNotes,
  bool gradingRequired = true,
}) =>
    MaterialApp(
      home: Directionality(
        textDirection: direction,
        child: Scaffold(
          body: SingleChildScrollView(
              child: QueueGradingPanel(
            entry: QueueEntry.fromJson({
              'id': 'entry-1',
              'student_id': 'student-1',
              'student_name': 'Maryam',
              'position': 1,
              'status': entryStatus,
              'grade': entryStatus == 'completed' ? entryGrade : null,
              'grade_notes': entryStatus == 'completed' ? entryNotes : null,
              'version': 2,
            }),
            gradingRequired: gradingRequired,
            lifecycle: lifecycle,
            assignedRange: const (
              surahId: 78,
              fromAyah: 1,
              toSurahId: 114,
              toAyah: 6
            ),
            onComplete: (grade, notes, recited) {
              onComplete(grade, notes);
              onRecited?.call(recited);
            },
            onCorrect: onCorrect,
          )),
        ),
      ),
    );
