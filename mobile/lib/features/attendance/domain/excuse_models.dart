import 'package:halaqaty_mobile/core/server_value.dart';
import 'package:halaqaty_mobile/features/attendance/data/attendance_api_client.dart';

/// State of an excuse request, named as in the contract. [unknown] is one that
/// this version does not know.
enum ExcuseStatus { pending, approved, rejected, unknown }

/// What a session card shows about the student's own request.
typedef ExcuseSummary = ({String id, ExcuseStatus status, bool isApplicable});

/// The session, or the planned occurrence of a schedule, that a student asks
/// to be excused from.
typedef ExcuseOccurrence = ({
  String circleId,
  String? sessionId,
  String? scheduleId,
  String? originalLocalDate,
});

/// One reviewer's recorded decision.
class ExcuseDecision {
  const ExcuseDecision({
    required this.decision,
    required this.decidedAt,
    required this.decidedByName,
  });

  final ExcuseStatus decision;
  final DateTime decidedAt;

  /// Null for an erased person whose name was not kept.
  final String? decidedByName;

  factory ExcuseDecision.fromJson(Map<String, dynamic> json) => ExcuseDecision(
        decision: ExcuseStatus.values
            .byNameOr(json['decision'], ExcuseStatus.unknown),
        decidedAt: DateTime.parse(json['decided_at'] as String),
        decidedByName: json['decided_by_name'] as String?,
      );
}

/// A student's private request. The server returns it only to the student and
/// the circle's current staff.
class ExcuseRequest {
  const ExcuseRequest({
    required this.id,
    required this.circleId,
    required this.circleName,
    required this.startsAt,
    required this.isApplicable,
    required this.attendanceStatus,
    required this.studentId,
    required this.studentName,
    required this.reason,
    required this.status,
    required this.version,
    required this.submittedAt,
    required this.decisions,
  });

  final String id;
  final String circleId;
  final String circleName;

  /// Null for an ad hoc session that has not started.
  final DateTime? startsAt;

  /// False once the session was cancelled or moved away.
  final bool isApplicable;

  /// Null until the session's attendance is final.
  final AttendanceStatus? attendanceStatus;

  /// Null, with [studentName], for an erased person whose name was not kept.
  final String? studentId;
  final String? studentName;

  /// Private. Null once the student closed their account.
  final String? reason;
  final ExcuseStatus status;

  /// Rises with every change, and is sent back to prove what was read.
  final int version;
  final DateTime submittedAt;

  /// Newest first.
  final List<ExcuseDecision> decisions;

  /// Whether the student may still change the reason.
  bool get canEdit =>
      isApplicable &&
      (status == ExcuseStatus.pending || status == ExcuseStatus.rejected);

  ExcuseSummary get summary =>
      (id: id, status: status, isApplicable: isApplicable);

  factory ExcuseRequest.fromJson(Map<String, dynamic> json) {
    final startsAt = json['starts_at'] as String?;
    final attendance = json['attendance_status'] as String?;
    return ExcuseRequest(
      id: json['id'] as String,
      circleId: json['circle_id'] as String,
      circleName: json['circle_name'] as String,
      startsAt: startsAt == null ? null : DateTime.parse(startsAt),
      isApplicable: json['is_applicable'] as bool,
      attendanceStatus:
          attendance == null ? null : AttendanceStatusWire.parse(attendance),
      studentId: json['student_id'] as String?,
      studentName: json['student_name'] as String?,
      reason: json['reason'] as String?,
      status:
          ExcuseStatus.values.byNameOr(json['status'], ExcuseStatus.unknown),
      version: json['version'] as int,
      submittedAt: DateTime.parse(json['submitted_at'] as String),
      decisions: [
        for (final decision in json['decisions'] as List<dynamic>)
          ExcuseDecision.fromJson(decision as Map<String, dynamic>),
      ],
    );
  }
}
