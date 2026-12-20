import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/attendance/domain/excuse_models.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';
import 'package:halaqaty_mobile/features/progress/data/progress_api_client.dart';

/// Reads and writes private excuse requests. The server decides who may.
class ExcuseApiClient {
  ExcuseApiClient(this._dio);

  final Dio _dio;

  Future<ProgressPage<List<ExcuseRequest>>> list(
    ProgressCredentials credentials,
    String circleId, {
    required ExcuseStatus status,
    String? cursor,
  }) =>
      _list(credentials, circleId, {
        'status': status.name,
        if (cursor != null) 'cursor': cursor,
      });

  /// The request of [studentId] for [occurrence], or null without one.
  ///
  /// The server limits a student to their own requests. Someone who has become
  /// staff since receives everyone's, so the owner is checked here too.
  Future<ExcuseRequest?> find(
    ProgressCredentials credentials,
    ExcuseOccurrence occurrence, {
    required String? studentId,
  }) async {
    final page =
        await _list(credentials, occurrence.circleId, _target(occurrence));
    return page.content
        .where((request) => request.studentId == studentId)
        .firstOrNull;
  }

  /// Whether the reader can see any request in the circle.
  Future<bool> hasAny(ProgressCredentials credentials, String circleId) async {
    final page = await _list(credentials, circleId, {'limit': 1});
    return page.content.isNotEmpty;
  }

  Future<ExcuseRequest> get(
    ProgressCredentials credentials,
    String requestId,
  ) async {
    final response = await _dio.get<Map<String, dynamic>>(
      _requestPath(requestId),
      options: _options(credentials),
    );
    return ExcuseRequest.fromJson(response.data!);
  }

  /// Sending the same [reason] again returns the first request.
  Future<ExcuseRequest> submit(
    ProgressCredentials credentials,
    ExcuseOccurrence occurrence,
    String reason,
  ) async {
    final response = await _dio.post<Map<String, dynamic>>(
      _circlePath(occurrence.circleId),
      data: {'target': _target(occurrence), 'reason': reason},
      options: _options(credentials),
    );
    return ExcuseRequest.fromJson(response.data!);
  }

  /// Replaces a pending reason, or explains again after a rejection.
  Future<ExcuseRequest> edit(
    ProgressCredentials credentials,
    ExcuseRequest request,
    String reason,
  ) async {
    final response = await _dio.patch<Map<String, dynamic>>(
      _requestPath(request.id),
      data: {'reason': reason, 'expected_version': request.version},
      options: _options(credentials),
    );
    return ExcuseRequest.fromJson(response.data!);
  }

  /// Repeating the decision in effect changes nothing.
  Future<ExcuseRequest> decide(
    ProgressCredentials credentials,
    ExcuseRequest request,
    ExcuseStatus decision,
  ) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '${_requestPath(request.id)}/decisions',
      data: {'decision': decision.name, 'expected_version': request.version},
      options: _options(credentials),
    );
    return ExcuseRequest.fromJson(response.data!);
  }

  Future<ProgressPage<List<ExcuseRequest>>> _list(
    ProgressCredentials credentials,
    String circleId,
    Map<String, Object> query,
  ) async {
    final response = await _dio.get<Map<String, dynamic>>(
      _circlePath(circleId),
      queryParameters: query,
      options: _options(credentials),
    );
    final body = response.data!;
    return (
      content: [
        for (final request in body['data'] as List<dynamic>)
          ExcuseRequest.fromJson(request as Map<String, dynamic>),
      ],
      nextCursor: body['next_cursor'] as String?,
    );
  }

  static String _circlePath(String circleId) =>
      '/circles/${Uri.encodeComponent(circleId)}/excuse-requests';

  static String _requestPath(String requestId) =>
      '/excuse-requests/${Uri.encodeComponent(requestId)}';

  /// A recurring occurrence is named by its schedule and date, because it has
  /// no session before it starts.
  static Map<String, String> _target(ExcuseOccurrence occurrence) {
    final scheduleId = occurrence.scheduleId;
    return scheduleId == null
        ? {'session_id': occurrence.sessionId!}
        : {
            'schedule_id': scheduleId,
            'original_local_date': occurrence.originalLocalDate!,
          };
  }

  static Options _options(ProgressCredentials credentials) => Options(headers: {
        'Authorization': 'Bearer ${credentials.token}',
        'X-Halaqaty-Session-ID': credentials.sessionId,
      });
}

final excuseApiClientProvider = Provider<ExcuseApiClient>(
  (ref) => ExcuseApiClient(ref.watch(dioProvider)),
);
