import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_models.dart';

typedef ProgressCredentials = ({String token, String sessionId});

/// One page of a cursor-paged response; the last page has no cursor.
typedef ProgressPage<T> = ({T content, String? nextCursor});

/// Reads the signed-in student's own progress.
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

  Future<ProgressPage<List<SessionHistoryItem>>> mySessions(
    ProgressCredentials credentials, {
    required bool practicedOnly,
    String? circleId,
    String? cursor,
  }) async {
    final body = await _get('/students/me/sessions/history', credentials, {
      'circle_id': circleId,
      'practiced_only': practicedOnly,
      'cursor': cursor,
    });
    return (
      content: parseProgressList(body['data'], SessionHistoryItem.fromJson),
      nextCursor: body['next_cursor'] as String?,
    );
  }

  Future<List<SurahProgress>> myQuranMap(
    ProgressCredentials credentials, {
    String? circleId,
  }) async {
    final body = await _get(
        '/students/me/progress', credentials, {'circle_id': circleId});
    return parseProgressList(body['surahs'], SurahProgress.fromJson);
  }

  Future<ProgressPage<SurahDetail>> mySurah(
    ProgressCredentials credentials, {
    required int surahId,
    String? circleId,
    String? cursor,
  }) async {
    final body = await _get('/students/me/progress/surahs/$surahId',
        credentials, {'circle_id': circleId, 'cursor': cursor});
    return (
      content: SurahDetail.fromJson(body),
      nextCursor: body['next_cursor'] as String?,
    );
  }

  Future<Recitation> myRecitation(
    ProgressCredentials credentials,
    String recitationId,
  ) async =>
      Recitation.fromJson(await _get(
        '/students/me/recitations/${Uri.encodeComponent(recitationId)}',
        credentials,
        const {},
      ));

  Future<Map<String, dynamic>> _get(
    String path,
    ProgressCredentials credentials,
    Map<String, Object?> query,
  ) async {
    final response = await _dio.get<Map<String, dynamic>>(
      path,
      queryParameters: {
        for (final MapEntry(:key, :value) in query.entries)
          if (value != null) key: value,
      },
      options: Options(headers: {
        'Authorization': 'Bearer ${credentials.token}',
        'X-Halaqaty-Session-ID': credentials.sessionId,
      }),
    );
    return response.data!;
  }
}

final progressApiClientProvider = Provider<ProgressApiClient>(
  (ref) => ProgressApiClient(ref.watch(dioProvider)),
);
