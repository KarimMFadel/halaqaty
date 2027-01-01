import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/sessions/application/student_turn.dart';
import 'package:halaqaty_mobile/features/sessions/data/queue_api_client.dart';

void main() {
  const me = 'student-me';

  test('no round: the turn waits for the teacher', () {
    final turn = studentTurn(null, me);
    expect(turn.kind, StudentTurnKind.noRound);
    expect(turn.canAskToSkip, isFalse);
  });

  test('counts only the waiting turns before mine', () {
    final turn = studentTurn(
        _queue([
          _entry('a', 1, 'completed'),
          _entry('b', 2, 'reciting'),
          _entry('c', 3, 'waiting'),
          _entry('d', 4, 'opted_out'),
          _entry('e', 5, 'waiting'),
          _entry('mine', 6, 'waiting', studentId: me),
          _entry('f', 7, 'waiting'),
        ]),
        me);
    expect(turn.kind, StudentTurnKind.waiting);
    expect(turn.before, 2);
    expect(turn.canAskToSkip, isTrue);
  });

  test('chosen: my waiting turn is the selected one', () {
    final turn = studentTurn(
        _queue([_entry('mine', 1, 'waiting', studentId: me)], selected: 'mine'),
        me);
    expect(turn.kind, StudentTurnKind.chosen);
    expect(turn.before, 0);
    expect(turn.canAskToSkip, isTrue);
  });

  for (final (name, chosen, mine) in [
    ('before mine', 1, 2),
    ('after mine', 2, 1),
  ]) {
    test('a chosen student $name is not counted, so mine is next', () {
      final turn = studentTurn(
          _queue([
            _entry('b', chosen, 'waiting'),
            _entry('mine', mine, 'waiting', studentId: me),
          ], selected: 'b'),
          me);
      expect(turn.kind, StudentTurnKind.waiting);
      expect(turn.before, 0);
      expect(turn.isNext, isTrue);
    });
  }

  test('only the first waiting student is next', () {
    final turn = studentTurn(
        _queue([
          _entry('b', 1, 'waiting'),
          _entry('mine', 2, 'waiting', studentId: me),
        ]),
        me);
    expect(turn.before, 1);
    expect(turn.isNext, isFalse);
  });

  test('nothing is said about a round in an unknown stage', () {
    final turn = studentTurn(
        _queue([_entry('mine', 1, 'waiting', studentId: me)],
            lifecycle: 'added_later'),
        me);
    expect(turn.kind, StudentTurnKind.unknown);
    expect(turn.canAskToSkip, isFalse);
  });

  test('nobody is next in a round that has not started', () {
    final turn = studentTurn(
        _queue([_entry('mine', 1, 'waiting', studentId: me)],
            lifecycle: 'prepared'),
        me);
    expect(turn.before, 0);
    expect(turn.isNext, isFalse);
  });

  for (final (status, kind) in [
    ('reciting', StudentTurnKind.reciting),
    ('completed', StudentTurnKind.finished),
    ('skipped', StudentTurnKind.skipped),
    ('opted_out', StudentTurnKind.optedOut),
  ]) {
    test('$status: nothing left to ask', () {
      final turn =
          studentTurn(_queue([_entry('mine', 1, status, studentId: me)]), me);
      expect(turn.kind, kind);
      expect(turn.canAskToSkip, isFalse);
    });
  }

  test('a turn closed by an early finish says the teacher finished', () {
    final turn = studentTurn(
        _queue([
          _entry('mine', 1, 'skipped', studentId: me, byFinish: true),
        ], lifecycle: 'finalized'),
        me);
    expect(turn.kind, StudentTurnKind.finishedByTeacher);
    expect(turn.canAskToSkip, isFalse);
  });

  test('a turn left waiting in a finished round says the round finished', () {
    final turn = studentTurn(
        _queue([_entry('mine', 1, 'waiting', studentId: me)],
            lifecycle: 'finalized'),
        me);
    expect(turn.kind, StudentTurnKind.finishedByTeacher);
    expect(turn.canAskToSkip, isFalse);
  });

  test('a prepared round shows the place but cannot be skipped yet', () {
    final turn = studentTurn(
        _queue([
          _entry('b', 1, 'waiting'),
          _entry('mine', 2, 'waiting', studentId: me),
        ], lifecycle: 'prepared'),
        me);
    expect(turn.kind, StudentTurnKind.waiting);
    expect(turn.before, 1);
    expect(turn.canAskToSkip, isFalse);
  });

  test('a student who is not in the round is told so', () {
    final turn = studentTurn(_queue([_entry('b', 1, 'waiting')]), me);
    expect(turn.kind, StudentTurnKind.notInRound);
    expect(turn.canAskToSkip, isFalse);
  });

  test('without a known user there is no own turn', () {
    final turn = studentTurn(_queue([_entry('b', 1, 'waiting')]), null);
    expect(turn.kind, StudentTurnKind.notInRound);
  });
}

QueueState _queue(
  List<Map<String, dynamic>> entries, {
  String lifecycle = 'active',
  String? selected,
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
      'grading_required': false,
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
    });

Map<String, dynamic> _entry(
  String id,
  int position,
  String status, {
  String? studentId,
  bool byFinish = false,
}) =>
    {
      'id': id,
      'student_id': studentId ?? 'student-$id',
      'student_name': id,
      'position': position,
      'status': status,
      if (byFinish) 'skipped_by_finish': true,
      'version': 1,
    };
