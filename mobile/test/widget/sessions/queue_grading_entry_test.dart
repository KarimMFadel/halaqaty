import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/sessions/data/queue_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_screen.dart';

void main() {
  QueueState queue(String status,
          {required bool graded, bool erased = false}) =>
      QueueState.fromJson({
        'session_id': 'session-1',
        'round_id': 'round-1',
        'round_number': 1,
        'round_type': 'revision',
        'lifecycle': 'active',
        'surah_id': 2,
        'from_ayah': 1,
        'to_ayah': 5,
        'grading_required': graded,
        'selected_entry_id': status == 'reciting' ? 'entry-1' : null,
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
        'entries': [
          {
            'id': 'entry-1',
            'student_id': erased ? null : 'student-1',
            'student_name': erased ? null : 'Student',
            'position': 1,
            'status': status,
            'version': 1,
          },
        ],
      });

  test('nobody gets their own turn to grade or correct', () {
    expect(queueGradingEntry(queue('reciting', graded: true), 'student-1'),
        isNull);
    expect(queueGradingEntry(queue('completed', graded: false), 'student-1'),
        isNull);
  });

  test('an erased student\'s turn is never graded or corrected', () {
    for (final status in ['reciting', 'completed']) {
      expect(
          queueGradingEntry(
              queue(status, graded: true, erased: true), 'teacher-1'),
          isNull);
    }
  });

  test('their own ungraded turn can still be finished', () {
    expect(queueGradingEntry(queue('reciting', graded: false), 'student-1')?.id,
        'entry-1');
  });

  test('another manager gets the turn', () {
    for (final status in ['reciting', 'completed']) {
      expect(queueGradingEntry(queue(status, graded: true), 'teacher-1')?.id,
          'entry-1');
    }
  });
}
