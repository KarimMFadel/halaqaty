import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/data/session_api_client.dart';

import 'disposable_accounts.dart';

class RealUser {
  const RealUser({required this.credentials, required this.userId});

  final ({String token, String sessionId}) credentials;
  final String userId;
}

/// A session on a real server that has not started, in a new circle whose
/// students already joined. Everything is closed again when the test ends.
class RealLiveSession {
  const RealLiveSession._({
    required this.dio,
    required this.teacher,
    required this.students,
    required this.circleId,
    required this.id,
  });

  final Dio dio;
  final RealUser teacher;
  final List<RealUser> students;
  final String circleId;
  final String id;

  /// Null when [hostEnvironment] has no accounts for [prefix].
  static Future<RealLiveSession?> create(
    String prefix,
    List<String> studentRoles,
    Map<String, String> hostEnvironment,
  ) async {
    final env = await integrationFixtureEnvironment(
        prefix, ['TEACHER', ...studentRoles], hostEnvironment, addTearDown);
    RealUser? user(String role) {
      final token = env['${prefix}_${role}_TOKEN'];
      final sessionId = env['${prefix}_${role}_SESSION'];
      final userId = env['${prefix}_${role}_USER_ID'];
      if (token == null || sessionId == null || userId == null) return null;
      return RealUser(
          credentials: (token: token, sessionId: sessionId), userId: userId);
    }

    final teacher = user('TEACHER');
    final students = studentRoles.map(user).nonNulls.toList();
    if (teacher == null || students.length != studentRoles.length) return null;

    final dio = Dio(BaseOptions(
        baseUrl:
            env['${prefix}_API_BASE_URL'] ?? 'http://localhost:8080/api/v1'));
    addTearDown(dio.close);
    final circles = CircleApiClient(dio);
    final sessions = SessionApiClient(dio);
    final (:token, :sessionId) = teacher.credentials;
    final circle = await circles.createCircle(
      idempotencyKey: 'create-${DateTime.now().microsecondsSinceEpoch}',
      firebaseIdToken: token,
      sessionId: sessionId,
      request: CreateCircleRequest(name: '$prefix circle'),
    );
    addTearDown(() => circles.archiveCircle(
        firebaseIdToken: token, sessionId: sessionId, circleId: circle.id));
    for (final student in students) {
      await circles.joinCircleByInvite(
        firebaseIdToken: student.credentials.token,
        sessionId: student.credentials.sessionId,
        inviteCode: circle.inviteCode,
      );
    }
    final session = await sessions.create(
        idempotencyKey: 'create-${DateTime.now().microsecondsSinceEpoch}',
        token: token,
        sessionId: sessionId,
        circleId: circle.id);
    addTearDown(() async {
      try {
        await sessions.end(
            token: token, sessionId: sessionId, liveSessionId: session.id);
      } on DioException catch (error) {
        // The test may have ended it already.
        if (error.response?.statusCode != 409) rethrow;
      }
    });
    return RealLiveSession._(
      dio: dio,
      teacher: teacher,
      students: students,
      circleId: circle.id,
      id: session.id,
    );
  }

  /// Joins through the API, as another phone would.
  Future<void> join(RealUser user) => SessionApiClient(dio).join(
      token: user.credentials.token,
      sessionId: user.credentials.sessionId,
      liveSessionId: id);
}
