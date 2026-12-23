import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_discovery_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_detail_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_discovery_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_join_screen.dart';
import 'package:integration_test/integration_test.dart';

import '../test/helpers/stub_auth_notifier.dart';
import '../test/helpers/halaqaty_test_app.dart';

final _publicCircle = CircleSummary(
  id: 'public-circle',
  name: 'حلقة عامة',
  description: 'للحفظ اليومي',
  maxCapacity: 30,
  genderRestriction: 'mixed',
  language: 'ar',
  createdAt: DateTime.utc(2026, 8, 1),
);

class _FlowApiClient extends CircleApiClient {
  _FlowApiClient({this.failPublicOnce = false}) : super(Dio());

  bool failPublicOnce;
  int publicJoinCalls = 0;
  Completer<CircleResponse>? pendingPublicJoin;

  /// ADR-039: the circle needs approval, so joins wait as requests.
  bool needsApproval = false;
  List<JoinRequest> waiting = [];

  @override
  Future<CircleDiscoveryPage> discoverCircles({
    required String firebaseIdToken,
    required String sessionId,
    String? query,
    String? cursor,
  }) async =>
      CircleDiscoveryPage(circles: [_publicCircle]);

  @override
  Future<List<CircleSummary>> listCircles({
    required String firebaseIdToken,
    required String sessionId,
  }) async =>
      const [];

  @override
  Future<List<JoinRequest>> listMyJoinRequests({
    required String firebaseIdToken,
    required String sessionId,
  }) async =>
      waiting;

  @override
  Future<void> cancelMyJoinRequest({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
  }) async {
    waiting = [
      for (final request in waiting)
        if (request.circleId != circleId) request,
    ];
  }

  @override
  Future<CircleJoinOutcome> joinPublicCircle({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
  }) async {
    publicJoinCalls++;
    if (failPublicOnce) {
      failPublicOnce = false;
      throw _conflict('circle has reached its maximum capacity');
    }
    if (needsApproval) {
      final request = JoinRequest(
        id: 'request-1',
        circleId: circleId,
        circleName: _publicCircle.name,
        requesterUserId: 'me',
        requesterDisplayName: 'أنا',
        state: 'pending',
        createdAt: DateTime.utc(2026, 8, 2),
      );
      waiting = [request];
      return CircleJoinOutcome.requested(request);
    }
    if (pendingPublicJoin case final pending?) {
      return CircleJoinOutcome.joined(await pending.future);
    }
    return CircleJoinOutcome.joined(_response(circleId, _publicCircle.name));
  }

  @override
  Future<CircleJoinOutcome> joinCircleByInvite({
    required String firebaseIdToken,
    required String sessionId,
    required String inviteCode,
  }) async {
    if (inviteCode == 'HLQ-DUP2') {
      throw _conflict('user is already a circle member');
    }
    if (inviteCode == 'HLQ-LMT5') {
      throw _conflict('user has reached the maximum of 10 circles');
    }
    return CircleJoinOutcome.joined(_response('private-circle', 'حلقة خاصة'));
  }
}

CircleResponse _response(String id, String name) => CircleResponse(
      id: id,
      name: name,
      inviteCode: 'HLQ-7X2K',
      inviteLink: 'https://halaqaty.app/join/HLQ-7X2K',
      createdAt: DateTime.utc(2026, 8, 1),
    );

DioException _conflict(String message) => DioException(
      requestOptions: RequestOptions(path: '/circles/join'),
      response: Response<Map<String, dynamic>>(
        requestOptions: RequestOptions(path: '/circles/join'),
        statusCode: 409,
        data: {
          'error': {'code': 'ERR_CONFLICT', 'message': message},
        },
      ),
    );

CircleDiscoveryController _controller([_FlowApiClient? api]) =>
    CircleDiscoveryController(
      apiClient: api ?? _FlowApiClient(),
      loadFirebaseIdToken: () async => 'firebase-token',
      readAuthState: () => const AuthState(sessionId: 'session-id'),
      logout: () async {},
    );

Widget _app(CircleDiscoveryController controller, Widget home,
        {TextDirection direction = TextDirection.rtl}) =>
    ProviderScope(
      overrides: [
        authControllerProvider.overrideWith((_) => StubAuthNotifier()),
        circleDiscoveryControllerProvider.overrideWith((_) => controller),
        // A successful public join opens the joined circle detail (FR-008).
        circleDetailProvider('public-circle').overrideWith(
          (_) => Future.value(_response('public-circle', 'حلقة عامة')),
        ),
      ],
      child: HalaqatyTestApp(
        builder: (context, child) => Directionality(
          textDirection: direction,
          child: child!,
        ),
        home: home,
      ),
    );

Future<void> _joinInvite(WidgetTester tester, String code) async {
  await tester.enterText(find.byKey(const Key('circleInviteField')), code);
  await tester.tap(find.byKey(const Key('circleInviteSubmitButton')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('confirmCircleJoinButton')));
  await tester.pumpAndSettle();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Circle join flow: supports public and private joins',
      (tester) async {
    final controller = _controller();

    await tester.pumpWidget(_app(controller, const CircleDiscoveryScreen()));
    await tester.pumpAndSettle();
    // Public circles live on the Discover tab; My circles is the default tab.
    await tester.tap(find.byKey(const Key('circleTabDiscover')));
    await tester.pumpAndSettle();
    expect(find.text('حلقة عامة'), findsOneWidget);

    await tester
        .ensureVisible(find.byKey(const Key('joinCircle-public-circle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('joinCircle-public-circle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirmCircleJoinButton')));
    await tester.pumpAndSettle();
    expect(controller.state.myCircles.single.id, 'public-circle');
    // The joined circle detail opens as the retained confirmation.
    expect(find.byType(CircleDetailScreen), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('openInviteJoinButton')));
    await tester.pumpAndSettle();
    await _joinInvite(tester, 'https://halaqaty.app/join/HLQ-7X2K');
    expect(controller.state.myCircles.last.id, 'private-circle');
  });

  testWidgets(
      'Approval circle: the request waits under My circles and can be '
      'withdrawn (ADR-039)', (tester) async {
    final api = _FlowApiClient()..needsApproval = true;
    final controller = _controller(api);
    await tester.pumpWidget(_app(controller, const CircleDiscoveryScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('circleTabDiscover')));
    await tester.pumpAndSettle();

    final join = find.byKey(const Key('joinCircle-public-circle'));
    await tester.ensureVisible(join);
    await tester.pumpAndSettle();
    await tester.tap(join);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirmCircleJoinButton')));
    await tester.pumpAndSettle();

    expect(find.byType(CircleDetailScreen), findsNothing);
    expect(find.byKey(const Key('joinRequestWaiting-public-circle')),
        findsOneWidget);
    expect(controller.state.myCircles, isEmpty);

    await tester.tap(find.byKey(const Key('circleTabMyCircles')));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const Key('myJoinRequest-public-circle')), findsOneWidget);
    // Large text can put it below the screen.
    await tester.ensureVisible(
        find.byKey(const Key('cancelJoinRequest-public-circle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('cancelJoinRequest-public-circle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('myJoinRequest-public-circle')), findsNothing);
    expect(api.waiting, isEmpty);
  });

  for (final direction in TextDirection.values) {
    testWidgets('public join reports full and retries once ($direction)',
        (tester) async {
      final api = _FlowApiClient(failPublicOnce: true);
      final controller = _controller(api);
      await tester.pumpWidget(_app(controller, const CircleDiscoveryScreen(),
          direction: direction));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('circleTabDiscover')));
      await tester.pumpAndSettle();
      final join = find.byKey(const Key('joinCircle-public-circle'));
      await tester.ensureVisible(join);
      await tester.pumpAndSettle();
      await tester.tap(join);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirmCircleJoinButton')));
      await tester.pumpAndSettle();
      expect(
        find.text(direction == TextDirection.rtl
            ? 'الحلقة مكتملة السعة'
            : 'This circle is full'),
        findsOneWidget,
      );
      expect(find.byType(CircleDetailScreen), findsNothing);
      expect(api.publicJoinCalls, 1);

      api.pendingPublicJoin = Completer<CircleResponse>();
      await tester.ensureVisible(join);
      await tester.pumpAndSettle();
      await tester.tap(join);
      await tester.pumpAndSettle();
      final confirm = tester.widget<FilledButton>(
          find.byKey(const Key('confirmCircleJoinButton')));
      confirm.onPressed!();
      confirm.onPressed!();
      await tester.pump();
      expect(api.publicJoinCalls, 2);
      api.pendingPublicJoin!.complete(_response('public-circle', 'حلقة عامة'));
      await tester.pumpAndSettle();
      expect(find.byType(CircleDetailScreen), findsOneWidget);
      expect(controller.state.myCircles.single.id, 'public-circle');
    });
  }

  for (final errorCase in <(String, CircleJoinFailure)>[
    ('HLQ-DUP2', CircleJoinFailure.alreadyMember),
    ('HLQ-LMT5', CircleJoinFailure.membershipLimit),
  ]) {
    testWidgets('Circle join flow: exposes ${errorCase.$2.name}',
        (tester) async {
      final controller = _controller();
      await tester.pumpWidget(_app(controller, const CircleJoinScreen()));

      await _joinInvite(tester, errorCase.$1);

      expect(controller.state.failure, errorCase.$2);
      expect(find.byKey(const Key('circleJoinError')), findsOneWidget);
    });
  }
}
