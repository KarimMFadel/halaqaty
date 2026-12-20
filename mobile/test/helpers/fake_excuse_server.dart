import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';

import 'stub_auth_notifier.dart';

typedef Json = Map<String, dynamic>;

/// Stands in for the excuse API at the HTTP boundary. It keeps requests, checks
/// versions, and repeats answers the way the contract says.
class FakeExcuseServer {
  FakeExcuseServer([List<Json> requests = const []]) : requests = [...requests];

  final List<Json> requests;
  final calls = <RequestOptions>[];

  /// Overrides the default response. Return JSON, an HTTP status to fail with,
  /// or null to keep the default. Throw to lose the connection.
  FutureOr<Object?> Function(RequestOptions call)? onCall;

  /// Pages of this size, when set.
  int? pageSize;

  Iterable<RequestOptions> callsWith(String method) =>
      calls.where((call) => call.method == method);

  Interceptor get interceptor =>
      InterceptorsWrapper(onRequest: (options, handler) async {
        calls.add(options);
        final Object body;
        try {
          body = await onCall?.call(options) ?? answer(options);
        } on Exception {
          handler.reject(DioException.connectionError(
              requestOptions: options, reason: 'offline'));
          return;
        }
        if (body is int) {
          handler.reject(DioException.badResponse(
            statusCode: body,
            requestOptions: options,
            response: Response(requestOptions: options, statusCode: body),
          ));
          return;
        }
        handler.resolve(Response<Json>(
            requestOptions: options, statusCode: 200, data: body as Json));
      });

  Dio get dio => Dio()..interceptors.add(interceptor);

  /// What the server does with [call]: JSON, or an HTTP status.
  Object answer(RequestOptions call) {
    final data = call.data as Map?;
    switch (call.uri.pathSegments) {
      case ['circles', final circleId, 'excuse-requests']:
        return call.method == 'GET'
            ? _page(circleId, call.queryParameters)
            : _submit(circleId, data!);
      case ['excuse-requests', final id, ...]:
        final request = requests.where((row) => row['id'] == id).firstOrNull;
        if (request == null) return 404;
        if (call.method == 'GET') return {...request};
        final decision = data!['decision'];
        if (decision != null && decision == request['status']) {
          return {...request};
        }
        if (data['expected_version'] != request['version']) return 409;
        if (decision == null) {
          request
            ..['reason'] = data['reason']
            ..['status'] = 'pending';
        } else {
          request
            ..['status'] = decision
            ..['decisions'] = [
              decisionJson(decision as String),
              ...request['decisions'] as List,
            ];
        }
        request['version'] = (request['version'] as int) + 1;
        return {...request};
      default:
        return 404;
    }
  }

  Object _page(String circleId, Json query) {
    final rows = [
      for (final row in requests)
        if (row['circle_id'] == circleId &&
            (query['status'] ?? row['status']) == row['status'] &&
            (query['session_id'] ?? (row['target'] as Map)['session_id']) ==
                (row['target'] as Map)['session_id'] &&
            (query['schedule_id'] ?? (row['target'] as Map)['schedule_id']) ==
                (row['target'] as Map)['schedule_id'])
          row,
    ];
    final size = pageSize;
    if (size == null) return {'data': rows, 'next_cursor': null};
    final start = int.parse(query['cursor'] as String? ?? '0');
    final end = start + size;
    return {
      'data': rows.skip(start).take(size).toList(),
      'next_cursor': end < rows.length ? '$end' : null,
    };
  }

  Object _submit(String circleId, Map<dynamic, dynamic> data) {
    final saved = excuseJson(
      'new',
      circleId: circleId,
      reason: data['reason'] as String,
      target: Json.from(data['target'] as Map),
    );
    requests.add(saved);
    return {...saved};
  }
}

/// A request of the student who is signed in by [pumpExcuse].
Json excuseJson(
  String id, {
  String circleId = 'fajr',
  String status = 'pending',
  String? reason = 'عندي امتحان في المدرسة.',
  String studentId = 'student-1',
  String studentName = 'أحمد محمد',
  bool isApplicable = true,
  String? attendance,
  String? startsAt = '2026-12-24T04:00:00Z',
  int version = 1,
  List<Json> decisions = const [],
  Json? target,
}) =>
    {
      'id': id,
      'circle_id': circleId,
      'circle_name': 'حلقة الفجر',
      'session_title': null,
      'starts_at': startsAt,
      'is_applicable': isApplicable,
      'attendance_status': attendance,
      'student_id': studentId,
      'student_name': studentName,
      'target': target ?? {'session_id': 'session-1'},
      'reason': reason,
      'status': status,
      'version': version,
      'submitted_at': '2026-12-19T18:15:00Z',
      'decisions': decisions,
    };

Json decisionJson(String decision, {String by = 'سالم حسن'}) => {
      'decision': decision,
      'decided_at': '2026-12-20T15:10:00Z',
      'decided_by_name': by,
    };

/// Signed in with a Cairo timezone, two hours ahead of UTC in winter.
AuthState signedInAs(String userId) => AuthState(
      status: AuthStatus.authenticated,
      sessionId: 'account-a',
      user: BackendUser(
        id: userId,
        firebaseUid: 'firebase-1',
        preferredLanguage: 'ar',
        timezone: 'Africa/Cairo',
        createdAt: DateTime.utc(2026),
      ),
    );

/// Pumps [screen] over a plain page, signed in as [userId].
Future<void> pumpExcuse(
  WidgetTester tester,
  FakeExcuseServer server,
  Widget screen, {
  String userId = 'student-1',
  List<Override> overrides = const [],
  bool rtl = true,
  Brightness brightness = Brightness.light,
  double textScale = 1,
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    // A fresh app each time, also when a test changes who is signed in.
    key: UniqueKey(),
    overrides: [
      dioProvider.overrideWithValue(server.dio),
      authControllerProvider.overrideWith(
          (_) => StubAuthNotifier(initialState: signedInAs(userId))),
      progressCredentialsProvider.overrideWithValue(
          () async => (token: 'token', sessionId: 'account-a')),
      ...overrides,
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: brightness == Brightness.light
          ? halaqatyLightTheme()
          : halaqatyDarkTheme(),
      home: const Scaffold(body: Text('origin page')),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: Directionality(
          textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
          child: child!,
        ),
      ),
    ),
  ));
  await openExcuse(tester, screen);
}

/// Opens [screen] over whatever [pumpExcuse] already shows.
Future<void> openExcuse(WidgetTester tester, Widget screen) async {
  unawaited(tester
      .state<NavigatorState>(find.byType(Navigator))
      .push(MaterialPageRoute<void>(builder: (_) => screen)));
  await tester.pumpAndSettle();
}
