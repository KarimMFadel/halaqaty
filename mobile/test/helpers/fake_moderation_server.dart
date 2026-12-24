import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/moderation_routes.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';

import 'fake_excuse_server.dart' show Json, signedInAs;
import 'halaqaty_test_app.dart';
import 'stub_auth_notifier.dart';

/// A refusal with its contract error code.
typedef Refusal = ({int status, String code});

/// Stands in for the F-022 API at the HTTP boundary.
class FakeModerationServer {
  FakeModerationServer({
    List<Json> reports = const [],
    List<Json> warnings = const [],
  })  : reports = [...reports],
        warnings = [...warnings];

  /// Full reports. The list serves their short form.
  final List<Json> reports;
  final List<Json> warnings;
  final calls = <RequestOptions>[];

  /// Answers a call instead of the default: JSON or a [Refusal]. Throw to lose
  /// the connection, or return null to keep the default.
  FutureOr<Object?> Function(RequestOptions call)? onCall;

  /// Pages of this size, when set.
  int? pageSize;

  Iterable<RequestOptions> callsWith(String method) =>
      calls.where((call) => call.method == method);

  Dio get dio => Dio()
    ..interceptors.add(InterceptorsWrapper(onRequest: (call, handler) async {
      calls.add(call);
      final Object body;
      try {
        body = await onCall?.call(call) ?? _answer(call);
      } on Exception {
        handler.reject(DioException.connectionError(
            requestOptions: call, reason: 'offline'));
        return;
      }
      if (body case (:final int status, :final String code)) {
        handler.reject(DioException.badResponse(
          statusCode: status,
          requestOptions: call,
          response: Response<Json>(
            requestOptions: call,
            statusCode: status,
            data: {
              'error': {'code': code, 'message': 'raw server text'},
            },
          ),
        ));
        return;
      }
      handler.resolve(Response<Json>(
          requestOptions: call, statusCode: 200, data: body as Json));
    }));

  static const _missing = (status: 404, code: 'ERR_NOT_FOUND');

  Object _answer(RequestOptions call) {
    final data = call.data as Map?;
    switch (call.uri.pathSegments) {
      case ['staff', 'reports']:
        return _page(call.queryParameters);
      case ['staff', 'reports', final id]:
        return _report(id) ?? _missing;
      case ['staff', 'reports', final id, 'decision']:
        final report = _report(id);
        if (report == null) return _missing;
        if (data!['decision'] == 'remove') {
          report['message'] = {...report['message'] as Json, 'deleted': true};
          if (report['outcome'] != null) return {...report};
        }
        report['outcome'] = switch (data['decision']) {
          'dismiss' => 'dismissed',
          'warn' => 'warned',
          'remove' => 'removed',
          _ => 'closed',
        };
        report['reviewed_at'] = '2026-12-25T10:00:00Z';
        return {...report};
      case ['staff', 'account-actions', final id, 'reversal']:
        for (final report in reports) {
          for (final action in report['history'] as List<Json>) {
            if (action['id'] != id) continue;
            action['counts'] = false;
            action['reversed_at'] = '2026-12-25T10:00:00Z';
          }
        }
        return <String, dynamic>{};
      case ['users', 'me', 'warnings']:
        return {'data': warnings};
      case ['users', 'me', 'warnings', final id, 'acknowledgement']:
        warnings.firstWhere((row) => row['id'] == id)['acknowledged_at'] =
            '2026-12-25T10:00:00Z';
        return <String, dynamic>{};
      default:
        return _missing;
    }
  }

  Json? _report(String id) =>
      reports.where((row) => row['id'] == id).firstOrNull;

  Object _page(Json query) {
    final isOpen = query['status'] == 'open';
    final rows = [
      for (final row in reports)
        if ((row['outcome'] == null) == isOpen) row,
    ];
    final start = int.parse(query['cursor'] as String? ?? '0');
    final end = start + (pageSize ?? rows.length);
    return {
      'data': rows.skip(start).take(end - start).toList(),
      'next_cursor': end < rows.length ? '$end' : null,
    };
  }
}

Json reportJson(
  String id, {
  String reason = 'harassment',
  String target = 'message',
  String? note,
  Json? reporter = const {'user_id': 'u-1', 'display_name': 'سالم حسن'},
  String? role = 'student',
  String? name = 'أحمد محمد',
  Json? message = textMessage,
  String? outcome,
  List<Json> history = const [],
  int otherReports = 0,
  int ownedCircles = 0,
  bool canWarn = true,
  bool canCloseForRepeat = false,
}) =>
    {
      'id': id,
      'created_at': '2026-12-24T08:00:00Z',
      'reason': reason,
      'target': target,
      'note': note,
      'reporter': reporter,
      'reporter_role': role,
      'reported': {'user_id': 'u-9', 'display_name': name},
      'message': target == 'message' ? message : null,
      'outcome': outcome,
      'reviewed_at': outcome == null ? null : '2026-12-24T09:00:00Z',
      'history': [for (final action in history) Json.of(action)],
      'other_reports': otherReports,
      'owned_circles': ownedCircles,
      'can_warn': canWarn,
      'can_close_for_repeat': canCloseForRepeat,
    };

const textMessage = {
  'id': 'm-1',
  'type': 'text',
  'content': 'كلام مسيء',
  'sent_at': '2026-12-24T07:30:00Z',
  'deleted': false,
  'media_url': null,
  'file_name': null,
  'mime_type': null,
};

Json actionJson(
  String id, {
  String kind = 'warning',
  bool counts = true,
  bool isFromThisReport = false,
}) =>
    {
      'id': id,
      'kind': kind,
      'reason': 'spam',
      'explanation': 'رسائل متكررة في الحلقة',
      'created_at': '2026-12-01T08:00:00Z',
      'expires_at': kind == 'warning' ? '2027-03-01T08:00:00Z' : null,
      'counts': counts,
      'reversed_at': null,
      'from_this_report': isFromThisReport,
    };

Json warningJson(String id, {String? acknowledgedAt, int ownedCircles = 0}) => {
      'id': id,
      'reason': 'harassment',
      'explanation': 'كتبت كلامًا مسيئًا في الحلقة',
      'created_at': '2026-12-01T08:00:00Z',
      'expires_at': '2027-03-01T08:00:00Z',
      'acknowledged_at': acknowledgedAt,
      'owned_circles': ownedCircles,
    };

/// The providers that make the app talk to [server] while signed in.
List<Override> moderationOverrides(FakeModerationServer server,
        {StubAuthNotifier? auth}) =>
    [
      dioProvider.overrideWithValue(server.dio),
      authControllerProvider.overrideWith((_) =>
          auth ?? StubAuthNotifier(initialState: signedInAs('person-1'))),
      progressCredentialsProvider.overrideWithValue(
          () async => (token: 'token', sessionId: 'account-a')),
    ];

/// Opens [path] over a plain page, with the F-022 routes.
Future<void> pumpModeration(
  WidgetTester tester,
  FakeModerationServer server,
  String path, {
  bool rtl = true,
  TransitionBuilder? builder,
  List<Override> overrides = const [],
}) async {
  final router = GoRouter(initialLocation: '/origin', routes: [
    GoRoute(
        path: '/origin',
        builder: (_, __) => const Scaffold(body: Text('origin page'))),
    ...moderationRoutes(),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
    // A fresh app each time, also when a test pumps twice.
    key: UniqueKey(),
    overrides: [...moderationOverrides(server), ...overrides],
    child: HalaqatyTestApp.router(
      brightness: Brightness.light,
      routerConfig: router,
      builder: builder ??
          (_, child) => Directionality(
              textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
              child: child!),
    ),
  ));
  unawaited(router.push(path));
  await tester.pumpAndSettle();
}

/// Leaves the app and comes back to it.
Future<void> leaveAndReturn(WidgetTester tester) async {
  for (final state in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
  await tester.pumpAndSettle();
}

/// Scrolls to [finder] and taps it.
Future<void> tapInView(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}
