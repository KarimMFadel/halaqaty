import 'package:halaqaty_mobile/features/progress/domain/progress_models.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_statistics.dart';

/// One student in a circle's summary of the last 30 days.
class CircleStudent {
  const CircleStudent({
    required this.studentId,
    required this.displayName,
    required this.attendance,
    required this.practice,
    this.isActiveMember,
    this.lastPracticedAt,
    this.mayNeedSupport = false,
    this.sessionsWithoutRecitation,
  });

  final String studentId;
  final String displayName;
  final ProgressRate attendance;
  final ProgressRate practice;

  /// Null for former staff, who are not told.
  final bool? isActiveMember;
  final DateTime? lastPracticedAt;

  /// The server's flag. Former staff never receive it.
  final bool mayNeedSupport;
  final int? sessionsWithoutRecitation;

  factory CircleStudent.fromJson(Map<String, dynamic> json) => CircleStudent(
        studentId: json['student_id'] as String,
        displayName: json['display_name'] as String,
        attendance:
            ProgressRate.fromJson(json['attendance'] as Map<String, dynamic>),
        practice:
            ProgressRate.fromJson(json['practice'] as Map<String, dynamic>),
        isActiveMember: json['is_active_member'] as bool?,
        lastPracticedAt:
            parseOptionalInstant(json['last_practiced_at'] as String?),
        mayNeedSupport: json['support_flag'] == true,
        sessionsWithoutRecitation: json['sessions_without_recitation'] as int?,
      );
}

/// A circle's students as its staff see them.
class CircleProgress {
  const CircleProgress({required this.students, this.accessUntil});

  final List<CircleStudent> students;

  /// When former staff lost access, or null for current staff.
  final DateTime? accessUntil;

  factory CircleProgress.fromJson(Map<String, dynamic> json) => CircleProgress(
        students: parseProgressList(json['data'], CircleStudent.fromJson),
        accessUntil: parseOptionalInstant(json['access_until'] as String?),
      );
}

/// A Surah that received weak grades in a circle.
class SurahInsight {
  const SurahInsight({
    required this.surahId,
    required this.nameArabic,
    required this.nameTransliterated,
    required this.weakGradeCount,
    required this.studentCount,
  });

  final int surahId;
  final String nameArabic;
  final String nameTransliterated;
  final int weakGradeCount;
  final int studentCount;

  factory SurahInsight.fromJson(Map<String, dynamic> json) => SurahInsight(
        surahId: json['surah_id'] as int,
        nameArabic: json['surah_name_arabic'] as String,
        nameTransliterated: json['surah_name_transliterated'] as String,
        weakGradeCount: json['weak_grade_count'] as int,
        studentCount: json['student_count'] as int,
      );
}

/// A circle the signed-in user taught or supervised until [accessUntil].
class FormerCircle {
  const FormerCircle({
    required this.circleId,
    required this.circleName,
    required this.accessUntil,
  });

  final String circleId;
  final String circleName;
  final DateTime accessUntil;

  factory FormerCircle.fromJson(Map<String, dynamic> json) => FormerCircle(
        circleId: json['circle_id'] as String,
        circleName: json['circle_name'] as String,
        accessUntil: DateTime.parse(json['access_until'] as String),
      );
}
