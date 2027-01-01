import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/features/attendance/data/attendance_api_client.dart';

/// Surah status decided by the server. A value this version does not know
/// parses as [unknown], so it cannot hide the rows around it.
enum SurahStatus {
  memorized('memorized'),
  inRevision('in_revision'),
  needsRecap('needs_recap'),
  inProgress('in_progress'),
  notStarted('not_started'),
  unknown(null);

  const SurahStatus(this.wire);

  final String? wire;
}

/// A teacher's memorization decision, or [unknown] like [SurahStatus].
enum AssessmentOutcome {
  memorized('memorized'),
  needsRevision('needs_revision'),
  deferred('deferred'),
  unknown(null);

  const AssessmentOutcome(this.wire);

  final String? wire;
}

/// A student as seen by the staff of one circle.
typedef StudentInCircle = ({String circleId, String studentId});

/// Whose progress a request reads, and from which circles.
///
/// Without a [studentId] it is the signed-in student, and a null [circleId]
/// then means all circles. Staff always name their own circle, and only a
/// current teacher may set [allCircles].
typedef ProgressScope = ({
  String? studentId,
  String? circleId,
  bool allCircles,
});

/// One circle in the student's history, current or left.
class CircleHistoryItem {
  const CircleHistoryItem({
    required this.circleId,
    required this.circleName,
    required this.isActiveMember,
  });

  final String circleId;
  final String circleName;
  final bool isActiveMember;

  factory CircleHistoryItem.fromJson(Map<String, dynamic> json) =>
      CircleHistoryItem(
        circleId: json['circle_id'] as String,
        circleName: json['circle_name'] as String,
        isActiveMember: json['is_active_member'] as bool,
      );
}

/// One completed recitation.
class Recitation {
  const Recitation({
    required this.id,
    required this.circleId,
    required this.circleName,
    required this.surahId,
    required this.surahNameArabic,
    required this.surahNameTransliterated,
    required this.fromAyah,
    required this.toAyah,
    required this.type,
    required this.completedAt,
    this.toSurahId,
    this.toSurahNameArabic,
    this.toSurahNameTransliterated,
    this.grade,
    this.notes,
    this.isHidden = false,
  });

  final String id;
  final String circleId;
  final String circleName;
  final int surahId;
  final String surahNameArabic;
  final String surahNameTransliterated;
  final int fromAyah;

  /// Set only when the recitation ended in another Surah, which [toAyah]
  /// then belongs to.
  final int? toSurahId;
  final String? toSurahNameArabic;
  final String? toSurahNameTransliterated;
  final int toAyah;

  /// Contract recitation type, labelled by `SessionUiLabels.roundTypeLabel`.
  final String type;
  final DateTime completedAt;

  /// Contract grade, labelled by `SessionUiLabels.gradeLabel`.
  final String? grade;
  final String? notes;

  /// True when the grade or note changed after former staff lost access, which
  /// hides both from them.
  final bool isHidden;

  RecitationRange get range => (
        surahId: surahId,
        fromAyah: fromAyah,
        toSurahId: toSurahId ?? surahId,
        toAyah: toAyah,
      );

  factory Recitation.fromJson(Map<String, dynamic> json) => Recitation(
        id: json['id'] as String,
        circleId: json['circle_id'] as String,
        circleName: json['circle_name'] as String,
        surahId: json['surah_id'] as int,
        surahNameArabic: json['surah_name_arabic'] as String,
        surahNameTransliterated: json['surah_name_transliterated'] as String,
        fromAyah: json['from_ayah'] as int,
        toSurahId: json['to_surah_id'] as int?,
        toSurahNameArabic: json['to_surah_name_arabic'] as String?,
        toSurahNameTransliterated:
            json['to_surah_name_transliterated'] as String?,
        toAyah: json['to_ayah'] as int,
        type: json['type'] as String,
        completedAt: DateTime.parse(json['completed_at'] as String),
        grade: json['grade'] as String?,
        notes: json['notes'] as String?,
        isHidden: json['updated_after_access'] == true,
      );
}

/// One session with the student's attendance and completed recitations.
class SessionHistoryItem {
  const SessionHistoryItem({
    required this.sessionId,
    required this.circleId,
    required this.circleName,
    required this.startedAt,
    required this.recitations,
    required this.isAttendanceRecorded,
    this.attendanceStatus,
  });

  final String sessionId;
  final String circleId;
  final String circleName;
  final DateTime startedAt;
  final List<Recitation> recitations;

  final bool isAttendanceRecorded;

  /// Null without a record, or for a status this version does not know.
  final AttendanceStatus? attendanceStatus;

  factory SessionHistoryItem.fromJson(Map<String, dynamic> json) {
    final status = json['attendance_status'] as String?;
    return SessionHistoryItem(
      sessionId: json['session_id'] as String,
      circleId: json['circle_id'] as String,
      circleName: json['circle_name'] as String,
      startedAt: DateTime.parse(json['started_at'] as String),
      recitations: parseProgressList(json['recitations'], Recitation.fromJson),
      isAttendanceRecorded: status != null,
      attendanceStatus: AttendanceStatus.values
          .where((known) => known.value == status)
          .firstOrNull,
    );
  }
}

/// The date the server's 30-day reminder uses.
class LastRevision {
  const LastRevision({required this.at, required this.isAssessment});

  final DateTime at;

  /// True when the approval set the date, not a recitation.
  final bool isAssessment;

  factory LastRevision.fromJson(Map<String, dynamic> json) => LastRevision(
        at: DateTime.parse(json['at'] as String),
        isAssessment: json['source'] == 'assessment',
      );
}

/// One Surah's status and coverage, as the server calculated them.
class SurahProgress {
  const SurahProgress({
    required this.surahId,
    required this.nameArabic,
    required this.nameTransliterated,
    required this.ayahCount,
    required this.status,
    required this.isStale,
    required this.coveredAyahs,
    required this.coveragePercent,
    this.lastRevision,
  });

  final int surahId;
  final String nameArabic;
  final String nameTransliterated;
  final int ayahCount;
  final SurahStatus status;
  final bool isStale;
  final int coveredAyahs;
  final double coveragePercent;

  /// Set only for a memorized Surah.
  final LastRevision? lastRevision;

  /// A test counts towards coverage but never starts a Surah.
  bool get hasOnlyTests => status == SurahStatus.notStarted && coveredAyahs > 0;

  factory SurahProgress.fromJson(Map<String, dynamic> json) {
    final revision = json['last_revision'] as Map<String, dynamic>?;
    return SurahProgress(
      surahId: json['surah_id'] as int,
      nameArabic: json['name_arabic'] as String,
      nameTransliterated: json['name_transliterated'] as String,
      ayahCount: json['ayah_count'] as int,
      status: SurahStatus.values.firstWhere(
          (status) => status.wire == json['status'],
          orElse: () => SurahStatus.unknown),
      isStale: json['is_stale'] as bool,
      coveredAyahs: json['covered_ayahs'] as int,
      coveragePercent: (json['coverage_percent'] as num).toDouble(),
      lastRevision: revision == null ? null : LastRevision.fromJson(revision),
    );
  }
}

/// All 114 Surahs of one student.
class QuranMapData {
  const QuranMapData({
    required this.surahs,
    this.canAssess = false,
    this.accessUntil,
  });

  final List<SurahProgress> surahs;

  /// True only for a current teacher of a current student, who may also see
  /// the student's other circles.
  final bool canAssess;

  /// When former staff lost access, or null for everyone else.
  final DateTime? accessUntil;

  factory QuranMapData.fromJson(Map<String, dynamic> json) => QuranMapData(
        surahs: parseProgressList(json['surahs'], SurahProgress.fromJson),
        canAssess: json['can_assess'] == true,
        accessUntil: parseOptionalInstant(json['access_until'] as String?),
      );
}

/// A teacher's recorded decision on one Surah.
class SurahAssessment {
  const SurahAssessment({
    required this.circleName,
    required this.outcome,
    required this.teacherName,
    required this.assessedAt,
  });

  final String circleName;
  final AssessmentOutcome outcome;

  /// Null for an erased person whose name was not kept.
  final String? teacherName;
  final DateTime assessedAt;

  factory SurahAssessment.fromJson(Map<String, dynamic> json) =>
      SurahAssessment(
        circleName: json['circle_name'] as String,
        outcome: AssessmentOutcome.values.firstWhere(
            (outcome) => outcome.wire == json['outcome'],
            orElse: () => AssessmentOutcome.unknown),
        teacherName: json['teacher_name'] as String?,
        assessedAt: DateTime.parse(json['assessed_at'] as String),
      );
}

/// An inclusive range of Ayahs.
typedef AyahRange = ({int from, int to});

/// One Surah with its decisions and one page of recitations.
class SurahDetail {
  const SurahDetail({
    required this.surah,
    required this.coveredRanges,
    required this.assessments,
    required this.recitations,
    this.canAssess = false,
    this.isAssessmentSuggested = false,
  });

  final SurahProgress surah;

  /// Merged by the server, in Ayah order.
  final List<AyahRange> coveredRanges;
  final List<SurahAssessment> assessments;
  final List<Recitation> recitations;
  final bool canAssess;
  final bool isAssessmentSuggested;

  /// The gaps between [coveredRanges].
  List<AyahRange> get remainingRanges {
    final gaps = <AyahRange>[];
    var next = 1;
    for (final covered in coveredRanges) {
      if (covered.from > next) gaps.add((from: next, to: covered.from - 1));
      next = covered.to + 1;
    }
    if (next <= surah.ayahCount) gaps.add((from: next, to: surah.ayahCount));
    return gaps;
  }

  factory SurahDetail.fromJson(Map<String, dynamic> json) => SurahDetail(
        surah: SurahProgress.fromJson(json['surah'] as Map<String, dynamic>),
        coveredRanges: parseProgressList(
          json['covered_ranges'],
          (range) =>
              (from: range['from_ayah'] as int, to: range['to_ayah'] as int),
        ),
        assessments:
            parseProgressList(json['assessments'], SurahAssessment.fromJson),
        recitations:
            parseProgressList(json['recitations'], Recitation.fromJson),
        canAssess: json['can_assess'] == true,
        isAssessmentSuggested: json['assessment_suggested'] == true,
      );
}

DateTime? parseOptionalInstant(String? instant) =>
    instant == null ? null : DateTime.parse(instant);

/// Parses a contract array of objects.
List<T> parseProgressList<T>(
  Object? rows,
  T Function(Map<String, dynamic> json) parse,
) =>
    [
      for (final row in rows as List<dynamic>)
        parse(row as Map<String, dynamic>)
    ];
