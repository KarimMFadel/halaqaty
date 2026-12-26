import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_join_requests_screen.dart';

JoinRequest _request(String id, String name) => JoinRequest(
      id: id,
      circleId: 'circle-1',
      circleName: 'حلقة النور',
      requesterUserId: 'user-$id',
      requesterDisplayName: name,
      state: 'pending',
      createdAt: DateTime.utc(2026, 8, 2),
    );

class _FakeCircleApi extends CircleApiClient {
  _FakeCircleApi({this.answerError, this.listError}) : super(Dio());

  final DioException? answerError;
  final DioException? listError;
  List<JoinRequest> waiting = [_request('r1', 'سارة'), _request('r2', 'Omar')];
  String joinPolicy = joinPolicyApproval;
  final answers = <(String, bool)>[];
  final policies = <String>[];

  @override
  Future<CircleResponse> getCircle({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
  }) async =>
      CircleResponse(
        id: circleId,
        name: 'حلقة النور',
        inviteCode: 'HLQ-7X2K',
        inviteLink: 'https://halaqaty.app/join/HLQ-7X2K',
        joinPolicy: joinPolicy,
        createdAt: DateTime.utc(2026, 8, 1),
      );

  @override
  Future<List<JoinRequest>> listJoinRequests({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
  }) async {
    if (listError case final error?) throw error;
    return waiting;
  }

  @override
  Future<JoinRequest> answerJoinRequest({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
    required String requestId,
    required bool accept,
  }) async {
    answers.add((requestId, accept));
    if (answerError case final error?) throw error;
    final answered = waiting.firstWhere((request) => request.id == requestId);
    waiting = [
      for (final request in waiting)
        if (request.id != requestId) request,
    ];
    return answered;
  }

  @override
  Future<CircleResponse> setJoinPolicy({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
    required String joinPolicy,
  }) async {
    policies.add(joinPolicy);
    this.joinPolicy = joinPolicy;
    return getCircle(firebaseIdToken: '', sessionId: '', circleId: circleId);
  }
}

DioException _conflict(String message) => DioException(
      requestOptions: RequestOptions(path: '/accept'),
      response: Response<Map<String, dynamic>>(
        requestOptions: RequestOptions(path: '/accept'),
        statusCode: 409,
        data: {
          'error': {'code': 'ERR_CONFLICT', 'message': message},
        },
      ),
    );

Future<void> _pump(WidgetTester tester, _FakeCircleApi api,
    {TextDirection direction = TextDirection.rtl}) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      circleCredentialsProvider.overrideWith(
        (_) => () => Future.value((token: 'token', sessionId: 'session')),
      ),
      circleApiClientProvider.overrideWithValue(api),
    ],
    child: MaterialApp(
      builder: (_, child) =>
          Directionality(textDirection: direction, child: child!),
      home: const CircleJoinRequestsScreen(circleId: 'circle-1'),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('staff accept one request and decline another', (tester) async {
    final api = _FakeCircleApi();
    await _pump(tester, api);

    expect(find.text('سارة'), findsOneWidget);
    expect(find.text('Omar'), findsOneWidget);
    await tester.tap(find.byKey(const Key('acceptJoinRequest-r1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('declineJoinRequest-r2')));
    await tester.pumpAndSettle();

    expect(api.answers, [('r1', true), ('r2', false)]);
    expect(find.byKey(const Key('noJoinRequests')), findsOneWidget);
  });

  testWidgets('a full circle keeps the request and says why', (tester) async {
    final api = _FakeCircleApi(
        answerError: _conflict('circle has reached its maximum capacity'));
    await _pump(tester, api);

    await tester.tap(find.byKey(const Key('acceptJoinRequest-r1')));
    await tester.pumpAndSettle();

    expect(find.text('الحلقة مكتملة السعة'), findsOneWidget);
    expect(find.byKey(const Key('joinRequest-r1')), findsOneWidget);
  });

  testWidgets('staff switch the circle back to open', (tester) async {
    final api = _FakeCircleApi();
    await _pump(tester, api);

    final toggle = find.byKey(const Key('joinApprovalSwitch'));
    expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
    await tester.tap(toggle);
    await tester.pumpAndSettle();

    expect(api.policies, [joinPolicyOpen]);
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
  });

  testWidgets('someone who is no longer staff is told so, without Retry',
      (tester) async {
    await _pump(
        tester,
        _FakeCircleApi(
          listError: DioException(
            requestOptions: RequestOptions(path: '/join-requests'),
            response: Response<Map<String, dynamic>>(
              requestOptions: RequestOptions(path: '/join-requests'),
              statusCode: 403,
            ),
          ),
        ));

    expect(find.byKey(const Key('joinRequestsNotStaff')), findsOneWidget);
    expect(find.text('إعادة المحاولة'), findsNothing);
  });

  testWidgets('the screen reads in English', (tester) async {
    await _pump(tester, _FakeCircleApi(), direction: TextDirection.ltr);

    expect(find.text('Join requests'), findsOneWidget);
    expect(find.text('Members need approval'), findsOneWidget);
    expect(find.text('Accept'), findsNWidgets(2));
  });
}
