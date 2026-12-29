import 'package:halaqaty_mobile/features/attendance/data/attendance_api_client.dart';
import 'package:halaqaty_mobile/features/progress/domain/next_assignment.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_models.dart';
import 'package:halaqaty_mobile/features/progress/domain/session_report.dart';
import 'package:halaqaty_mobile/features/progress/domain/session_summary.dart';

/// 24 December 2026, 7:30 PM in Cairo.
final sampleSessionStart = DateTime.utc(2026, 12, 24, 17, 30);

Recitation sampleTurn({
  String type = 'new_memorization',
  String? grade = 'good',
  int surahId = 67,
  String arabic = 'الملك',
  String english = 'Al-Mulk',
  int from = 1,
  int to = 15,
  String? endArabic,
  String? endEnglish,
  String? notes,
}) =>
    Recitation(
      id: 'recitation',
      circleId: 'circle-1',
      circleName: 'حلقة الفجر',
      surahId: surahId,
      surahNameArabic: arabic,
      surahNameTransliterated: english,
      fromAyah: from,
      toSurahNameArabic: endArabic,
      toSurahNameTransliterated: endEnglish,
      toAyah: to,
      type: type,
      grade: grade,
      notes: notes,
      completedAt: sampleSessionStart,
    );

AttendanceRecord sampleAttendance(
  AttendanceStatus status, {
  String? userId = 'student-1',
  String? name = 'ليلى حسن',
  String? reason,
}) =>
    AttendanceRecord(
      sessionId: 'session-1',
      userId: userId,
      displayName: name,
      status: status,
      source: 'automatic',
      correction: reason == null
          ? null
          : AttendanceCorrection.fromJson({
              'actor_id': 'teacher-1',
              'at': '2026-12-24T18:00:00Z',
              'reason': reason,
              'previous_status': 'absent',
              'new_status': status.value,
            }),
    );

OpenPart samplePart(int surahId, int from, int to,
        {int? toSurahId, int? restFrom}) =>
    (
      range: (
        surahId: surahId,
        fromAyah: from,
        toSurahId: toSurahId ?? surahId,
        toAyah: to
      ),
      rest: restFrom == null
          ? null
          : (
              surahId: surahId,
              fromAyah: restFrom,
              toSurahId: toSurahId ?? surahId,
              toAyah: to
            ),
      setAt: sampleSessionStart,
    );

/// The first student of the approved picture, unless told otherwise.
SessionReport sampleReport({
  ReportLanguage language = ReportLanguage.arabic,
  String name = 'ليلى حسن',
  AttendanceRecord? attendance,
  bool isAttendanceRecorded = true,
  List<Recitation>? turns,
  OpenParts? assignment,
  Set<ReportPhrase> phrases = const {},
  String ownWords = '',
}) =>
    SessionReport(
      student: SessionStudent(
        id: 'student-1',
        name: name,
        attendance: isAttendanceRecorded
            ? attendance ?? sampleAttendance(AttendanceStatus.present)
            : null,
        turns: turns ??
            [
              sampleTurn(),
              sampleTurn(
                  type: 'revision',
                  grade: 'excellent',
                  surahId: 68,
                  arabic: 'القلم',
                  english: 'Al-Qalam',
                  to: 33),
            ],
      ),
      language: language,
      timezone: 'Africa/Cairo',
      circleName: 'حلقة الفجر',
      startedAt: sampleSessionStart,
      assignment: assignment ??
          {
            AssignmentPart.newMemorization: samplePart(67, 16, 30),
            AssignmentPart.nearRevision: samplePart(67, 1, 15),
          },
      phrases: phrases,
      ownWords: ownWords,
    );
