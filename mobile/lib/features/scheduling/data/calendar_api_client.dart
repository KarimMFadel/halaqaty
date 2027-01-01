import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/server_value.dart';
import 'package:halaqaty_mobile/features/attendance/domain/excuse_models.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';
import 'package:halaqaty_mobile/features/scheduling/data/schedule_api_client.dart';

class CalendarItem {
  const CalendarItem({
    required this.occurrenceKey,
    required this.circleId,
    required this.circleName,
    required this.title,
    required this.startsAt,
    required this.endsAt,
    required this.planningTimezone,
    required this.state,
    this.sessionId,
    this.version,
    this.viewerRole,
    this.scheduleId,
    this.originalLocalDate,
    this.excuse,
  });

  final String occurrenceKey;
  final String? sessionId;
  final String circleId;
  final String circleName;
  final String title;
  final DateTime startsAt;
  final DateTime endsAt;
  final String planningTimezone;
  final String state;

  /// One-off planned-session version for `expected_version` edits; null for
  /// recurring occurrences.
  final int? version;

  /// The reader's current role in the circle: `student`, `teacher`, or
  /// `supervisor`.
  final String? viewerRole;

  /// Both are null for a one-off session.
  final String? scheduleId;
  final String? originalLocalDate;

  /// The student's own excuse request. Staff never receive one here.
  final ExcuseSummary? excuse;

  factory CalendarItem.fromJson(Map<String, dynamic> json) => CalendarItem(
        occurrenceKey: json['occurrence_key'] as String,
        sessionId: json['session_id'] as String?,
        circleId: json['circle_id'] as String,
        circleName: json['circle_name'] as String,
        title: json['title'] as String,
        startsAt: DateTime.parse(json['starts_at'] as String).toUtc(),
        endsAt: DateTime.parse(json['ends_at'] as String).toUtc(),
        planningTimezone: json['planning_timezone'] as String,
        state: json['state'] as String,
        version: json['version'] as int?,
        viewerRole: json['viewer_role'] as String?,
        scheduleId: json['schedule_id'] as String?,
        originalLocalDate: json['original_local_date'] as String?,
        excuse: _excuse(json),
      );

  static ExcuseSummary? _excuse(Map<String, dynamic> json) {
    final request = json['excuse_request'] as Map<String, dynamic>?;
    if (request == null) return null;
    return (
      id: request['id'] as String,
      status:
          ExcuseStatus.values.byNameOr(request['status'], ExcuseStatus.unknown),
      isApplicable: json['state'] != 'cancelled',
    );
  }
}

class CalendarWarning {
  const CalendarWarning({
    required this.warningId,
    required this.firstCircleName,
    required this.secondCircleName,
    required this.overlapStartsAt,
    required this.overlapEndsAt,
  });

  final String warningId;
  final String firstCircleName;
  final String secondCircleName;
  final DateTime overlapStartsAt;
  final DateTime overlapEndsAt;

  factory CalendarWarning.fromJson(Map<String, dynamic> json) =>
      CalendarWarning(
        warningId: json['warning_id'] as String,
        firstCircleName: json['first_circle_name'] as String,
        secondCircleName: json['second_circle_name'] as String,
        overlapStartsAt:
            DateTime.parse(json['overlap_starts_at'] as String).toUtc(),
        overlapEndsAt:
            DateTime.parse(json['overlap_ends_at'] as String).toUtc(),
      );
}

List<CalendarWarning> calendarWarningsFromConflict(Object? response) {
  if (response is! Map<String, dynamic>) return const [];
  final error = response['error'];
  if (error is! Map<String, dynamic>) return const [];
  final warnings = error['warnings'];
  if (warnings is! Map<String, dynamic>) return const [];
  final items = warnings['warnings'];
  if (items is! List<dynamic>) return const [];
  return items
      .whereType<Map<String, dynamic>>()
      .map(CalendarWarning.fromJson)
      .toList(growable: false);
}

class CalendarMonth {
  const CalendarMonth({required this.items, required this.warnings});

  final List<CalendarItem> items;
  final List<CalendarWarning> warnings;
}

class CalendarApiClient {
  CalendarApiClient(this._dio);

  final Dio _dio;

  Future<CalendarMonth> getMonth({
    required String token,
    required String sessionId,
    required DateTime month,
  }) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/calendar/me',
      queryParameters: {'month': _monthKey(month)},
      options: Options(headers: _authHeaders(token, sessionId)),
    );
    final body = response.data!;
    final warningsResult = body['warnings'] as Map<String, dynamic>;
    return CalendarMonth(
      items: (body['items'] as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(CalendarItem.fromJson)
          .toList(growable: false),
      warnings: (warningsResult['warnings'] as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(CalendarWarning.fromJson)
          .toList(growable: false),
    );
  }

  Future<CalendarItem> createOneOff({
    required String token,
    required String sessionId,
    required String circleId,
    required SchedulePlanInput plan,
    required String idempotencyKey,
    bool confirmOverlaps = false,
    List<String> confirmedWarningIDs = const [],
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/circles/$circleId/planned-sessions',
      data: {
        ...plan.toJson(),
        'confirm_overlaps': confirmOverlaps,
        'confirmed_warning_ids': confirmedWarningIDs,
      },
      options: Options(headers: {
        ..._authHeaders(token, sessionId),
        'Idempotency-Key': idempotencyKey,
      }),
    );
    return CalendarItem.fromJson(response.data!);
  }

  /// Starts recurring occurrence [localDate] of [scheduleId] once, creating
  /// its session on first start, and returns the live session ID. Starting an
  /// already-live occurrence again returns the same session.
  Future<String> startOccurrence({
    required String token,
    required String sessionId,
    required String circleId,
    required String scheduleId,
    required String localDate,
    required String idempotencyKey,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/circles/$circleId/schedules/$scheduleId/occurrences/$localDate/start',
      options: Options(headers: {
        ..._authHeaders(token, sessionId),
        'Idempotency-Key': idempotencyKey,
      }),
    );
    final session = response.data!['session'] as Map<String, dynamic>;
    return session['id'] as String;
  }

  /// Starts one-off planned session [plannedSessionId] through the same
  /// endpoint as an ad-hoc session. Repeating it is safe.
  Future<void> startOneOff({
    required String token,
    required String sessionId,
    required String plannedSessionId,
  }) =>
      _dio.post<Map<String, dynamic>>(
        '/sessions/$plannedSessionId/start',
        options: Options(headers: _authHeaders(token, sessionId)),
      );

  /// Edits ([plan]) or cancels ([cancelled]) one unstarted one-off planned
  /// session through `PATCH /sessions/{id}/planned-details`.
  Future<CalendarItem> changeOneOff({
    required String token,
    required String sessionId,
    required String plannedSessionId,
    required int expectedVersion,
    required String idempotencyKey,
    SchedulePlanInput? plan,
    bool? cancelled,
    bool confirmOverlaps = false,
    List<String> confirmedWarningIDs = const [],
  }) async {
    final response = await _dio.patch<Map<String, dynamic>>(
      '/sessions/$plannedSessionId/planned-details',
      data: {
        'expected_version': expectedVersion,
        if (plan != null) 'plan': plan.toJson(),
        if (cancelled != null) 'cancelled': cancelled,
        'confirm_overlaps': confirmOverlaps,
        if (plan != null) 'confirmed_warning_ids': confirmedWarningIDs,
      },
      options: Options(headers: {
        ..._authHeaders(token, sessionId),
        'Idempotency-Key': idempotencyKey,
      }),
    );
    return CalendarItem.fromJson(response.data!);
  }

  Map<String, String> _authHeaders(String token, String sessionId) => {
        'Authorization': 'Bearer $token',
        'X-Halaqaty-Session-ID': sessionId,
      };

  String _monthKey(DateTime month) =>
      '${month.year.toString().padLeft(4, '0')}-'
      '${month.month.toString().padLeft(2, '0')}';
}

final calendarApiClientProvider = Provider<CalendarApiClient>(
  (ref) => CalendarApiClient(ref.watch(dioProvider)),
);
