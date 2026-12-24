import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';
import 'package:halaqaty_mobile/features/moderation/domain/moderation_models.dart';
import 'package:halaqaty_mobile/features/progress/data/progress_api_client.dart';

/// Report review for app staff, and the signed-in person's own warnings. The
/// server decides who may.
class ModerationApiClient {
  ModerationApiClient(this._dio);

  final Dio _dio;

  Future<ProgressPage<List<ReportSummary>>> reports(
    ProgressCredentials credentials, {
    required ReportListStatus status,
    String? cursor,
  }) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/staff/reports',
      queryParameters: {
        'status': status.name,
        if (cursor != null) 'cursor': cursor,
      },
      options: _options(credentials),
    );
    final body = response.data!;
    return (
      content: [
        for (final report in body['data'] as List<dynamic>)
          ReportSummary.fromJson(report as Map<String, dynamic>),
      ],
      nextCursor: body['next_cursor'] as String?,
    );
  }

  Future<StaffReport> report(
      ProgressCredentials credentials, String reportId) async {
    final response = await _dio.get<Map<String, dynamic>>(
      _reportPath(reportId),
      options: _options(credentials),
    );
    return StaffReport.fromJson(response.data!);
  }

  Future<StaffReport> dismiss(
          ProgressCredentials credentials, String reportId) =>
      _decide(credentials, reportId, const {'decision': 'dismiss'});

  /// Deletes the reported message without a decision about the person.
  Future<StaffReport> removeMessage(
          ProgressCredentials credentials, String reportId) =>
      _decide(credentials, reportId, const {'decision': 'remove'});

  Future<StaffReport> confirmBreach(ProgressCredentials credentials,
          String reportId, ConfirmedBreach breach) =>
      _decide(credentials, reportId, breach.toJson());

  Future<StaffReport> _decide(ProgressCredentials credentials, String reportId,
      Map<String, dynamic> decision) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '${_reportPath(reportId)}/decision',
      data: decision,
      options: _options(credentials),
    );
    return StaffReport.fromJson(response.data!);
  }

  Future<void> reverse(
    ProgressCredentials credentials,
    String actionId, {
    required String note,
  }) =>
      _dio.post<void>(
        '/staff/account-actions/${Uri.encodeComponent(actionId)}/reversal',
        data: {'note': note.trim()},
        options: _options(credentials),
      );

  Future<List<AccountWarning>> myWarnings(
      ProgressCredentials credentials) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/users/me/warnings',
      options: _options(credentials),
    );
    return [
      for (final warning in response.data!['data'] as List<dynamic>)
        AccountWarning.fromJson(warning as Map<String, dynamic>),
    ];
  }

  /// Repeating it succeeds.
  Future<void> acknowledgeWarning(
          ProgressCredentials credentials, String warningId) =>
      _dio.post<void>(
        '/users/me/warnings/${Uri.encodeComponent(warningId)}/acknowledgement',
        options: _options(credentials),
      );

  static String _reportPath(String reportId) =>
      '/staff/reports/${Uri.encodeComponent(reportId)}';

  static Options _options(ProgressCredentials credentials) => Options(headers: {
        'Authorization': 'Bearer ${credentials.token}',
        'X-Halaqaty-Session-ID': credentials.sessionId,
      });
}

final moderationApiClientProvider = Provider<ModerationApiClient>(
  (ref) => ModerationApiClient(ref.watch(dioProvider)),
);
