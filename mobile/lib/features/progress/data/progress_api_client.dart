import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/features/progress/domain/circle_progress.dart';
import 'package:halaqaty_mobile/features/progress/domain/next_assignment.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_models.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_statistics.dart';
import 'package:halaqaty_mobile/features/progress/domain/quran_divisions.dart';
import 'package:halaqaty_mobile/features/progress/domain/session_summary.dart';

typedef ProgressCredentials = ({String token, String sessionId});

/// One page of a cursor-paged response; the last page has no cursor.
typedef ProgressPage<T> = ({T content, String? nextCursor});

/// Reads progress as the student or as circle staff. The server decides what
/// the signed-in user may see.
class ProgressApiClient {
  ProgressApiClient(this._dio);

  static const _circlesPerPage = 100;

  final Dio _dio;

  Future<ProgressPage<List<CircleHistoryItem>>> myCircles(
    ProgressCredentials credentials, {
    String? cursor,
  }) async {
    final body = await _get('/students/me/circles/history', credentials,
        {'limit': _circlesPerPage, 'cursor': cursor});
    return (
      content: parseProgressList(body['data'], CircleHistoryItem.fromJson),
      nextCursor: body['next_cursor'] as String?,
    );
  }

  Future<ProgressPage<List<SessionHistoryItem>>> sessions(
    ProgressCredentials credentials,
    ProgressScope scope, {
    required bool practicedOnly,
    String? cursor,
  }) async {
    final body = await _get(
      scope.studentId == null
          ? '/students/me/sessions/history'
          : '${_studentPath(scope)}/sessions',
      credentials,
      {
        ..._scopeQuery(scope),
        // Staff lists have no such filter.
        if (scope.studentId == null) 'practiced_only': practicedOnly,
        'cursor': cursor,
      },
    );
    return (
      content: parseProgressList(body['data'], SessionHistoryItem.fromJson),
      nextCursor: body['next_cursor'] as String?,
    );
  }

  Future<QuranMapData> quranMap(
    ProgressCredentials credentials,
    ProgressScope scope,
  ) async =>
      QuranMapData.fromJson(
          await _get(_studentPath(scope), credentials, _scopeQuery(scope)));

  Future<List<DivisionCoverage>> divisionCoverage(
    ProgressCredentials credentials,
    ProgressScope scope,
    DivisionLevel level,
  ) async {
    final body = await _get('${_studentPath(scope)}/divisions', credentials,
        {..._scopeQuery(scope), 'level': level.name});
    _requireDivisions(body['data']);
    return parseProgressList(body['data'], DivisionCoverage.fromJson);
  }

  Future<QuranDivisions> quranDivisions(ProgressCredentials credentials) async {
    final body = await _get('/quran/divisions', credentials);
    _requireDivisions(body['segments']);
    return QuranDivisions.fromJson(body);
  }

  /// An empty list means that the server's boundaries are missing. That is a
  /// failure to load, not a Quran without divisions.
  static void _requireDivisions(Object? divisions) {
    if (divisions case []) {
      throw const FormatException('The server has no division boundaries.');
    }
  }

  Future<ProgressPage<SurahDetail>> surah(
    ProgressCredentials credentials,
    ProgressScope scope, {
    required int surahId,
    String? cursor,
  }) async {
    final body = await _get('${_studentPath(scope)}/surahs/$surahId',
        credentials, {..._scopeQuery(scope), 'cursor': cursor});
    return (
      content: SurahDetail.fromJson(body),
      nextCursor: body['next_cursor'] as String?,
    );
  }

  /// Totals of [days], or of the server's default range, whose last day is the
  /// student's current day or the day former staff left.
  Future<ProgressStatistics> statistics(
    ProgressCredentials credentials,
    ProgressScope scope, {
    required String period,
    DayRange? days,
  }) async =>
      ProgressStatistics.fromJson(
          await _get('${_studentPath(scope)}/stats', credentials, {
        ..._scopeQuery(scope),
        'period': period,
        if (days case final days?) ...{
          'from_date': formatDay(days.from),
          'to_date': formatDay(days.to),
        },
      }));

  Future<CircleProgress> circleProgress(
    ProgressCredentials credentials,
    String circleId,
  ) async =>
      CircleProgress.fromJson(
          await _get('${_circlePath(circleId)}/progress', credentials));

  Future<List<SurahInsight>> surahInsights(
    ProgressCredentials credentials,
    String circleId,
  ) async {
    final body =
        await _get('${_circlePath(circleId)}/surah-insights', credentials);
    return parseProgressList(body['data'], SurahInsight.fromJson);
  }

  Future<List<FormerCircle>> formerCircles(
      ProgressCredentials credentials) async {
    final body = await _get('/progress/former-circles', credentials);
    return parseProgressList(body['data'], FormerCircle.fromJson);
  }

  /// Records a teacher's decision. Sending the same [idempotencyKey] again
  /// returns the first record instead of adding another.
  Future<SurahAssessment> assess(
    ProgressCredentials credentials,
    StudentInCircle student, {
    required int surahId,
    required AssessmentOutcome outcome,
    required String idempotencyKey,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '${_staffPath(student.circleId, student.studentId)}'
      '/surahs/$surahId/assessments',
      data: {'outcome': outcome.wire},
      options: Options(headers: {
        ..._headers(credentials),
        'Idempotency-Key': idempotencyKey,
      }),
    );
    return SurahAssessment.fromJson(response.data!);
  }

  Future<Recitation> myRecitation(
    ProgressCredentials credentials,
    String recitationId,
  ) async =>
      Recitation.fromJson(await _get(
        '/students/me/recitations/${Uri.encodeComponent(recitationId)}',
        credentials,
      ));

  Future<List<MyAssignment>> myAssignments(
      ProgressCredentials credentials) async {
    final body = await _get('/students/me/assignments', credentials);
    return parseProgressList(body['data'], myAssignmentFromJson);
  }

  /// The open parts of every current student, by student ID.
  Future<Map<String, OpenParts>> circleAssignments(
    ProgressCredentials credentials,
    String circleId,
  ) async {
    final body =
        await _get('${_circlePath(circleId)}/assignments', credentials);
    return Map.fromEntries(parseProgressList(
        body['data'],
        (json) => MapEntry(
            json['student_id'] as String, openPartsFromJson(json['parts']))));
  }

  /// Every completed turn of one ended session, oldest first.
  Future<List<SessionTurn>> sessionTurns(
    ProgressCredentials credentials, {
    required String circleId,
    required String sessionId,
  }) async {
    final body = await _get(
        '${_circlePath(circleId)}/sessions/'
        '${Uri.encodeComponent(sessionId)}/recitations',
        credentials);
    return parseProgressList(body['data'], sessionTurnFromJson);
  }

  /// Sets the named parts, or clears those without a range. Returns what is
  /// open afterwards.
  Future<OpenParts> updateAssignment(
    ProgressCredentials credentials,
    StudentInCircle student,
    Map<AssignmentPart, RecitationRange?> changes,
  ) async {
    final response = await _dio.patch<Map<String, dynamic>>(
      '${_circlePath(student.circleId)}/assignments/'
      '${Uri.encodeComponent(student.studentId)}',
      data: {
        for (final MapEntry(key: part, value: range) in changes.entries)
          part.wire: range?.toJson(),
      },
      options: Options(headers: _headers(credentials)),
    );
    return openPartsFromJson(response.data!['parts']);
  }

  static String _circlePath(String circleId) =>
      '/circles/${Uri.encodeComponent(circleId)}';

  static String _staffPath(String circleId, String studentId) =>
      '${_circlePath(circleId)}/progress/${Uri.encodeComponent(studentId)}';

  static String _studentPath(ProgressScope scope) => switch (scope) {
        (:final studentId?, :final circleId?, allCircles: _) =>
          _staffPath(circleId, studentId),
        _ => '/students/me/progress',
      };

  static Map<String, Object?> _scopeQuery(ProgressScope scope) =>
      scope.studentId == null
          ? {'circle_id': scope.circleId}
          : {if (scope.allCircles) 'scope': 'all'};

  static Map<String, String> _headers(ProgressCredentials credentials) => {
        'Authorization': 'Bearer ${credentials.token}',
        'X-Halaqaty-Session-ID': credentials.sessionId,
      };

  Future<Map<String, dynamic>> _get(
    String path,
    ProgressCredentials credentials, [
    Map<String, Object?> query = const {},
  ]) async {
    final response = await _dio.get<Map<String, dynamic>>(
      path,
      queryParameters: {
        for (final MapEntry(:key, :value) in query.entries)
          if (value != null) key: value,
      },
      options: Options(headers: _headers(credentials)),
    );
    return response.data!;
  }
}

final progressApiClientProvider = Provider<ProgressApiClient>(
  (ref) => ProgressApiClient(ref.watch(dioProvider)),
);
