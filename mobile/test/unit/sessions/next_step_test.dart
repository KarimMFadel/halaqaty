import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/sessions/data/queue_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room/next_step.dart';

/// Every row of the table in F-020 story 3.
void main() {
  const teacher = 'teacher-1';

  test('no round: Prepare a round', () {
    final step = teacherNextStep(null, currentUserId: teacher);
    expect(step.main, NextStepAction.prepareRound);
    expect(step.beside, isNull);
  });

  test('nobody chosen: Next, by the name of the first waiting student', () {
    final step = teacherNextStep(
        _queue([
          _entry('a', 1, 'completed'),
          _entry('c', 3, 'waiting'),
          _entry('b', 2, 'waiting'),
        ]),
        currentUserId: teacher);
    expect(step.main, NextStepAction.next);
    expect(step.studentName, 'b');
    expect(step.beside, isNull);
  });

  test('student chosen: Start recitation, with Skip beside it', () {
    final step = teacherNextStep(
        _queue([_entry('a', 1, 'waiting')], selected: 'a'),
        currentUserId: teacher);
    expect(step.main, NextStepAction.start);
    expect(step.beside, NextStepAction.skip);
    expect(step.entryId, 'a');
    expect(step.skipNeedsConfirmation, isFalse);
  });

  test('reciting: Finish recitation, with Skip that asks first', () {
    final step = teacherNextStep(
        _queue([_entry('a', 1, 'reciting')], selected: 'a'),
        currentUserId: teacher);
    expect(step.main, NextStepAction.finishRecitation);
    expect(step.beside, NextStepAction.skip);
    expect(step.skipNeedsConfirmation, isTrue);
    expect(step.mainEnabled, isTrue);
  });

  test('grading: Save grade, with Back', () {
    final step = teacherNextStep(
        _queue([_entry('a', 1, 'reciting')], selected: 'a', graded: true),
        currentUserId: teacher,
        gradingEntryId: 'a');
    expect(step.main, NextStepAction.saveGrade);
    expect(step.beside, NextStepAction.back);
  });

  test('confirming the range without grades: the same place, with Back', () {
    final step = teacherNextStep(
        _queue([_entry('a', 1, 'reciting')], selected: 'a'),
        currentUserId: teacher,
        gradingEntryId: 'a');
    expect(step.main, NextStepAction.saveGrade);
    expect(step.beside, NextStepAction.back);
  });

  test('a grading mark for a turn that already ended is not kept', () {
    final step = teacherNextStep(
        _queue([_entry('a', 1, 'completed'), _entry('b', 2, 'waiting')],
            graded: true),
        currentUserId: teacher,
        gradingEntryId: 'a');
    expect(step.main, NextStepAction.next);
  });

  test('a turn of an unknown status keeps the round from being ended', () {
    final step = teacherNextStep(
        _queue([_entry('a', 1, 'completed'), _entry('b', 2, 'added_later')],
            nextPreparedNumber: 2),
        currentUserId: teacher);
    expect(step.main, isNull);
  });

  test('every turn ended and another round prepared: Start round n', () {
    final step = teacherNextStep(
        _queue([_entry('a', 1, 'completed'), _entry('b', 2, 'skipped')],
            nextPreparedNumber: 2),
        currentUserId: teacher);
    expect(step.main, NextStepAction.startRound);
    expect(step.roundNumber, 2);
  });

  test('every turn ended and none prepared: Prepare a new round', () {
    final step = teacherNextStep(
        _queue([_entry('a', 1, 'completed'), _entry('b', 2, 'opted_out')]),
        currentUserId: teacher);
    expect(step.main, NextStepAction.prepareNewRound);
  });

  test('no round running and none prepared: Prepare a new round', () {
    final step = teacherNextStep(
        _queue([_entry('a', 1, 'skipped')], lifecycle: 'finalized'),
        currentUserId: teacher);
    expect(step.main, NextStepAction.prepareNewRound);
  });

  test('a late joiner brings back Next by their name', () {
    final step = teacherNextStep(
        _queue([
          _entry('a', 1, 'completed'),
          _entry('late', 2, 'waiting'),
        ], nextPreparedNumber: 2),
        currentUserId: teacher);
    expect(step.main, NextStepAction.next);
    expect(step.studentName, 'late');
  });

  test('an empty round waits for students, and is not counted as ended', () {
    final step = teacherNextStep(_queue(const [], nextPreparedNumber: 2),
        currentUserId: teacher);
    expect(step.main, isNull);
  });

  test('a round that has not started yet offers no turn action', () {
    final step = teacherNextStep(
        _queue([_entry('a', 1, 'waiting')], lifecycle: 'prepared'),
        currentUserId: teacher);
    expect(step.main, isNull);
  });

  test('after a role change nobody grades their own recitation', () {
    final step = teacherNextStep(
        _queue([_entry('me', 1, 'reciting', studentId: teacher)],
            selected: 'me', graded: true),
        currentUserId: teacher);
    expect(step.main, NextStepAction.finishRecitation);
    expect(step.mainEnabled, isFalse);
    expect(step.beside, NextStepAction.skip);
  });

  test('their own ungraded turn can still be finished', () {
    final step = teacherNextStep(
        _queue([_entry('me', 1, 'reciting', studentId: teacher)],
            selected: 'me'),
        currentUserId: teacher);
    expect(step.mainEnabled, isTrue);
  });

  test('an erased student is announced as such, never graded', () {
    final step = teacherNextStep(
        _queue([_entry('gone', 1, 'reciting', erased: true)],
            selected: 'gone', graded: true),
        currentUserId: teacher);
    expect(step.main, NextStepAction.finishRecitation);
    expect(step.mainEnabled, isFalse);
    expect(step.studentName, isNull);
  });
}

QueueState _queue(
  List<Map<String, dynamic>> entries, {
  String lifecycle = 'active',
  String? selected,
  bool graded = false,
  int? nextPreparedNumber,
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
      'grading_required': graded,
      'selected_entry_id': selected,
      'version': 1,
      'policy': const {
        'population': 'present_at_activation',
        'unfinished_finalization': 'mark_unfinished_skipped',
        'opt_out': 'approval_required',
        'grade_visibility': 'managers_and_student',
        'grade_correction': 'audited_any_time',
        'version': 1,
      },
      'preorder': const <Object>[],
      'entries': entries,
      if (nextPreparedNumber != null)
        'next_prepared_round': {
          'round_id': 'round-$nextPreparedNumber',
          'round_number': nextPreparedNumber,
          'round_type': 'revision',
          'version': 1,
          'surah_id': 2,
          'from_ayah': 6,
          'to_ayah': 10,
          'grading_required': false,
          'preorder': const <Object>[],
        },
    });

Map<String, dynamic> _entry(
  String id,
  int position,
  String status, {
  String? studentId,
  bool erased = false,
}) =>
    {
      'id': id,
      'student_id': erased ? null : (studentId ?? 'student-$id'),
      'student_name': erased ? null : id,
      'position': position,
      'status': status,
      'version': 1,
    };
