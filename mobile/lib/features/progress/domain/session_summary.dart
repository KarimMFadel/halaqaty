import 'package:halaqaty_mobile/core/deleted_user.dart';
import 'package:halaqaty_mobile/features/attendance/data/attendance_api_client.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_models.dart';

/// One completed turn of a session, with the student who recited it.
typedef SessionTurn = ({
  String studentId,
  String studentName,
  Recitation recitation,
});

SessionTurn sessionTurnFromJson(Map<String, dynamic> json) => (
      studentId: json['student_id'] as String,
      studentName: json['student_name'] as String,
      recitation:
          Recitation.fromJson(json['recitation'] as Map<String, dynamic>),
    );

/// One student of an ended session.
class SessionStudent {
  const SessionStudent({
    required this.id,
    required this.name,
    this.attendance,
    this.turns = const [],
  });

  final String id;

  /// As the server sends it: "Member" for a person who gave no name.
  final String name;

  /// Null in a session that was held before attendance was recorded.
  final AttendanceRecord? attendance;

  /// Completed turns, oldest first.
  final List<Recitation> turns;
}

/// The students of an ended session. Deleted people keep no ID, so nobody can
/// say whether they recited.
typedef SessionSummary = ({
  List<SessionStudent> recited,
  List<SessionStudent> notRecited,
  List<AttendanceRecord> deleted,
});

/// Joins attendance with the completed turns, each group by name.
SessionSummary summarizeSession(
    List<AttendanceRecord> records, List<SessionTurn> turns) {
  final turnsOf = <String, List<Recitation>>{};
  final names = <String, String>{};
  for (final turn in turns) {
    turnsOf.putIfAbsent(turn.studentId, () => []).add(turn.recitation);
    names[turn.studentId] = turn.studentName;
  }
  final attendance = <String, AttendanceRecord>{};
  for (final record in records) {
    if (record.userId case final id?) {
      attendance[id] = record;
      final name = record.displayName ?? '';
      names[id] = name.isEmpty ? serverMemberName : name;
    }
  }
  final students = [
    for (final MapEntry(key: id, value: name) in names.entries)
      SessionStudent(
        id: id,
        name: name,
        attendance: attendance[id],
        turns: turnsOf[id] ?? const [],
      ),
  ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return (
    recited: [...students.where((student) => student.turns.isNotEmpty)],
    notRecited: [...students.where((student) => student.turns.isEmpty)],
    deleted: [...records.where((record) => record.userId == null)],
  );
}
