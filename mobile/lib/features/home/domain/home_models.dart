import 'package:halaqaty_mobile/core/server_value.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/features/attendance/domain/excuse_models.dart';
import 'package:halaqaty_mobile/features/progress/domain/next_assignment.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_models.dart';

/// Everything Home shows, as the server worked it out (F-024). A part that is
/// null has nothing to say, and its card is not shown.
class Home {
  const Home({
    required this.generatedAt,
    this.learning,
    this.circles,
    this.start,
  });

  /// The server's time, which countdowns start from.
  final DateTime generatedAt;

  /// What the person learns, as a student.
  final HomeLearning? learning;

  /// What the person teaches or supervises.
  final HomeCircles? circles;

  /// For a person without an active circle.
  final HomeStart? start;

  bool get hasBothRoles => learning != null && circles != null;

  // The phone keeps the news on the bell, so they are not read here.
  factory Home.fromJson(Map<String, dynamic> json) => Home(
        generatedAt: DateTime.parse(json['generated_at'] as String),
        learning: _optional(json['learning'], HomeLearning.fromJson),
        circles: _optional(json['circles'], HomeCircles.fromJson),
        start: _optional(json['start'], _startFromJson),
      );

  /// The next session of each side.
  Iterable<HomeSession> get sessions =>
      [learning?.session, circles?.session].nonNulls;
}

enum HomeSessionState {
  upcoming,
  due,
  live,

  /// A state from a newer server, about which nothing true can be said.
  unknown,
}

/// The next session of one side, or the one that is live.
class HomeSession {
  const HomeSession({
    required this.state,
    required this.circleId,
    required this.circleName,
    required this.startsAt,
    this.sessionId,
    this.endsAt,
    this.excuse,
  });

  final HomeSessionState state;
  final String circleId;
  final String circleName;
  final DateTime startsAt;

  /// Set when live.
  final String? sessionId;

  /// Set when not live.
  final DateTime? endsAt;

  /// The student's own request.
  final ExcuseStatus? excuse;

  factory HomeSession.fromJson(Map<String, dynamic> json) => HomeSession(
        state: HomeSessionState.values
            .byNameOr(json['state'], HomeSessionState.unknown),
        circleId: json['circle_id'] as String,
        circleName: json['circle_name'] as String,
        startsAt: DateTime.parse(json['starts_at'] as String),
        sessionId: json['session_id'] as String?,
        endsAt: parseOptionalInstant(json['ends_at'] as String?),
        excuse: ExcuseStatus.values.asNameMap()[json['excuse_status']],
      );
}

class HomeLearning {
  const HomeLearning({
    required this.juz,
    this.session,
    this.assignment,
    this.completesSurahId,
    this.weakGrade,
    this.improvement,
    this.proof,
    this.milestone,
    this.revision,
    this.steadySessions,
  });

  /// The recited share of each of the 30 Juz', in percent.
  final List<double> juz;
  final HomeSession? session;
  final MyAssignment? assignment;

  /// The Surah whose recitation the open parts complete.
  final int? completesSurahId;
  final HomePassage? weakGrade;
  final HomePassage? improvement;

  /// A passage that went from a weak grade to good or excellent.
  final HomePassage? proof;
  final HomeMilestone? milestone;
  final HomeRevision? revision;

  /// How many attended sessions in a row had a recitation, when that is a run.
  final int? steadySessions;

  factory HomeLearning.fromJson(Map<String, dynamic> json) => HomeLearning(
        juz: _juzFromJson(json['journey']),
        session: _optional(json['session'], HomeSession.fromJson),
        assignment: _optional(json['assignment'], myAssignmentFromJson),
        completesSurahId: (json['assignment']
            as Map<String, dynamic>?)?['completes_surah_id'] as int?,
        weakGrade: _optional(json['weak_grade'], HomePassage.fromJson),
        improvement: _optional(json['improvement'], HomePassage.fromJson),
        proof: _optional(json['proof'], HomePassage.fromJson),
        milestone: _optional(
            json['milestone'],
            (json) => (
                  surahId: json['surah_id'] as int,
                  ayahCount: json['ayah_count'] as int,
                  covered: json['covered_ayahs'] as int,
                )),
        revision: _optional(
            json['revision'],
            (json) => (
                  upTo7: json['up_to_7'] as int,
                  upTo14: json['up_to_14'] as int,
                  upTo21: json['up_to_21'] as int,
                  under30: json['under_30'] as int,
                  stale: json['stale'] as int,
                )),
        steadySessions: json['steady_sessions'] as int?,
      );
}

typedef HomeMilestone = ({int surahId, int ayahCount, int covered});

/// Memorised Surahs by days since their last revision.
typedef HomeRevision = ({
  int upTo7,
  int upTo14,
  int upTo21,
  int under30,
  int stale,
});

typedef HomeGradeStep = ({String grade, DateTime completedAt});

/// One passage and how its grade changed.
class HomePassage {
  const HomePassage({
    required this.recitationId,
    required this.range,
    required this.steps,
    this.note,
  });

  /// The latest recitation.
  final String recitationId;
  final RecitationRange range;

  /// Oldest first.
  final List<HomeGradeStep> steps;

  /// The teacher's note on the latest recitation.
  final String? note;

  factory HomePassage.fromJson(Map<String, dynamic> json) => HomePassage(
        recitationId: json['recitation_id'] as String,
        range: recitationRangeFromJson(json['range'] as Map<String, dynamic>),
        steps: parseProgressList(
            json['steps'],
            (step) => (
                  grade: step['grade'] as String,
                  completedAt: DateTime.parse(step['completed_at'] as String),
                )),
        note: json['note'] as String?,
      );
}

typedef HomeStudent = ({String id, String name});
typedef HomeReadiness = ({
  int studentCount,
  List<HomeStudent> withoutAssignment
});

/// Entries of one circle. [requestId] is set for a single excuse.
typedef HomeCircleCount = ({
  String circleId,
  String circleName,
  int count,
  String? requestId,
});

/// A fully recited Surah that waits for the teacher's decision.
typedef HomeAssessment = ({
  String circleId,
  String circleName,
  HomeStudent student,
  int surahId,
});

/// What waits for this person's answer, over all their circles.
typedef HomeWaiting = ({
  List<HomeCircleCount> joinRequests,
  List<HomeCircleCount> excuses,
  List<HomeAssessment> assessments,
});

extension HomeWaitingCount on HomeWaiting {
  int get count => joinRequests.total + excuses.total + assessments.length;
}

extension HomeCircleCounts on List<HomeCircleCount> {
  int get total => fold(0, (sum, circle) => sum + circle.count);
}

/// A student without a recitation for long. The days count from joining when
/// [hasRecited] is false.
typedef HomeNeedsYou = ({
  String circleId,
  String circleName,
  HomeStudent student,
  int daysSince,
  bool hasRecited,
});

typedef HomeSessionTotals = ({
  String sessionId,
  int attended,
  int recited,
  int students,
});

/// Ended sessions of one circle, oldest first.
typedef HomeLastSessions = ({
  String circleId,
  String circleName,
  List<HomeSessionTotals> sessions,
});

typedef HomeCompletion = ({String circleId, HomeStudent student, int surahId});

/// Students who finished a Surah this week, with no weak grade left in it. [students]
/// names the first of them.
typedef HomeGoodNews = ({int studentCount, List<HomeCompletion> students});

class HomeCircles {
  const HomeCircles({
    required this.canAssess,
    required this.waiting,
    this.needsYou = const [],
    this.session,
    this.readiness,
    this.lastSessions,
    this.goodNews,
  });

  /// Whether the person is the teacher of a circle, who decides on Surahs.
  final bool canAssess;
  final HomeWaiting waiting;

  /// Longest first.
  final List<HomeNeedsYou> needsYou;
  final HomeSession? session;

  /// Who has an assignment, in the circle of [session].
  final HomeReadiness? readiness;
  final HomeLastSessions? lastSessions;
  final HomeGoodNews? goodNews;

  factory HomeCircles.fromJson(Map<String, dynamic> json) {
    final waiting = json['waiting'] as Map<String, dynamic>;
    return HomeCircles(
      canAssess: json['can_assess'] as bool,
      waiting: (
        joinRequests:
            parseProgressList(waiting['join_requests'], _circleCountFromJson),
        excuses: parseProgressList(waiting['excuses'], _circleCountFromJson),
        assessments: parseProgressList(
            waiting['assessments'],
            (json) => (
                  circleId: json['circle_id'] as String,
                  circleName: json['circle_name'] as String,
                  student: _studentFromJson(json['student']),
                  surahId: json['surah_id'] as int,
                )),
      ),
      needsYou: parseProgressList(
          json['needs_you'],
          (json) => (
                circleId: json['circle_id'] as String,
                circleName: json['circle_name'] as String,
                student: _studentFromJson(json['student']),
                daysSince: json['days_since'] as int,
                hasRecited: json['has_recited'] as bool,
              )),
      session: _optional(json['session'], HomeSession.fromJson),
      readiness: _optional(
          json['readiness'],
          (json) => (
                studentCount: json['student_count'] as int,
                withoutAssignment: parseProgressList(
                    json['without_assignment'], _studentFromJson),
              )),
      lastSessions: _optional(
          json['last_sessions'],
          (json) => (
                circleId: json['circle_id'] as String,
                circleName: json['circle_name'] as String,
                sessions: parseProgressList(
                    json['sessions'],
                    (session) => (
                          sessionId: session['session_id'] as String,
                          attended: session['attended'] as int,
                          recited: session['recited'] as int,
                          students: session['students'] as int,
                        )),
              )),
      goodNews: _optional(
          json['good_news'],
          (json) => (
                studentCount: json['student_count'] as int,
                students: parseProgressList(
                    json['students'],
                    (completion) => (
                          circleId: completion['circle_id'] as String,
                          student: _studentFromJson(completion['student']),
                          surahId: completion['surah_id'] as int,
                        )),
              )),
    );
  }
}

/// Waiting invitations, the person's own join requests, and their journey.
typedef HomeStart = ({int invitations, int joinRequests, List<double> juz});

HomeStart _startFromJson(Map<String, dynamic> json) => (
      invitations: json['invitations'] as int,
      joinRequests: json['join_requests'] as int,
      juz: _juzFromJson(json['journey']),
    );

HomeCircleCount _circleCountFromJson(Map<String, dynamic> json) => (
      circleId: json['circle_id'] as String,
      circleName: json['circle_name'] as String,
      count: json['count'] as int,
      requestId: json['request_id'] as String?,
    );

HomeStudent _studentFromJson(Object? json) {
  final student = json as Map<String, dynamic>;
  return (
    id: student['student_id'] as String,
    name: student['display_name'] as String,
  );
}

List<double> _juzFromJson(Object? journey) => [
      for (final share in (journey as Map<String, dynamic>)['juz'] as List)
        (share as num).toDouble()
    ];

T? _optional<T>(Object? json, T Function(Map<String, dynamic> json) parse) =>
    json == null ? null : parse(json as Map<String, dynamic>);
