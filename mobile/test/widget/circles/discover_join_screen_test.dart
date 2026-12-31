import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_discovery_controller.dart';
import 'package:halaqaty_mobile/features/circles/application/create_circle_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_detail_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_discovery_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_join_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/create_circle_screen.dart';

import '../../helpers/stub_auth_notifier.dart';

final _publicCircle = CircleSummary(
  id: 'circle-public',
  name: 'حلقة النور',
  description: 'حفظ القرآن',
  maxCapacity: 20,
  genderRestriction: 'female',
  language: 'ar',
  createdAt: DateTime.utc(2026, 8, 1),
);

final _approvalCircle = CircleSummary(
  id: 'circle-approval',
  name: 'حلقة الفجر',
  description: null,
  maxCapacity: 20,
  genderRestriction: 'unspecified',
  language: 'ar',
  joinPolicy: joinPolicyApproval,
  createdAt: DateTime.utc(2026, 8, 1),
);

JoinRequest _waiting(String circleId, String circleName) => JoinRequest(
      id: 'request-$circleId',
      circleId: circleId,
      circleName: circleName,
      requesterUserId: 'me',
      requesterDisplayName: 'أنا',
      state: 'pending',
      createdAt: DateTime.utc(2026, 8, 2),
    );

final _memberCircle = CircleSummary(
  id: 'circle-member',
  name: 'حلقتي',
  description: 'حلقة مسجل بها',
  maxCapacity: 20,
  genderRestriction: 'unspecified',
  language: 'ar',
  createdAt: DateTime.utc(2026, 8, 1),
);

class _StubCircleApiClient extends CircleApiClient {
  _StubCircleApiClient({this.discoveryCompleter}) : super(Dio());

  final Completer<CircleDiscoveryPage>? discoveryCompleter;
  List<CircleSummary> discovered = [_publicCircle];
  List<CircleSummary> memberships = const [];
  DioException? membershipsError;
  DioException? discoveryError;
  DioException? joinError;
  Completer<CircleResponse>? joinCompleter;
  int joinCalls = 0;
  String? joinedCircleId;
  String? joinedInviteCode;

  /// When set, joins wait for approval and return this request.
  JoinRequest? requestOnJoin;
  List<JoinRequest> myRequests = const [];
  List<String> cancelledRequestCircleIds = [];
  DioException? cancelError;

  @override
  Future<List<JoinRequest>> listMyJoinRequests({
    required String firebaseIdToken,
    required String sessionId,
  }) async =>
      myRequests;

  @override
  Future<void> cancelMyJoinRequest({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
  }) async {
    cancelledRequestCircleIds.add(circleId);
    if (cancelError case final error?) throw error;
  }

  @override
  Future<List<CircleSummary>> listCircles({
    required String firebaseIdToken,
    required String sessionId,
  }) async {
    if (membershipsError case final error?) throw error;
    return memberships;
  }

  @override
  Future<CircleDiscoveryPage> discoverCircles({
    required String firebaseIdToken,
    required String sessionId,
    String? query,
    String? cursor,
  }) async {
    if (discoveryError case final error?) throw error;
    if (discoveryCompleter case final completer?) return completer.future;
    return CircleDiscoveryPage(circles: discovered);
  }

  @override
  Future<CircleJoinOutcome> joinPublicCircle({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
  }) async {
    joinCalls++;
    joinedCircleId = circleId;
    if (joinCompleter case final completer?) {
      return CircleJoinOutcome.joined(await completer.future);
    }
    if (joinError case final error?) throw error;
    if (requestOnJoin case final request?) {
      return CircleJoinOutcome.requested(request);
    }
    return CircleJoinOutcome.joined(
        _joinedCircle(circleId, _publicCircle.name));
  }

  @override
  Future<CircleJoinOutcome> joinCircleByInvite({
    required String firebaseIdToken,
    required String sessionId,
    required String inviteCode,
  }) async {
    joinCalls++;
    joinedInviteCode = inviteCode;
    if (joinError case final error?) throw error;
    if (requestOnJoin case final request?) {
      return CircleJoinOutcome.requested(request);
    }
    return CircleJoinOutcome.joined(
        _joinedCircle('circle-private', 'حلقة خاصة'));
  }

  @override
  Future<CircleResponse> createCircle({
    required String firebaseIdToken,
    required String sessionId,
    required CreateCircleRequest request,
    required String idempotencyKey,
  }) async =>
      CircleResponse(
        id: 'circle-1',
        name: request.name,
        inviteCode: 'HLQ-7X2K',
        inviteLink: 'https://halaqaty.app/join/HLQ-7X2K',
        createdAt: DateTime.utc(2026, 8, 1),
      );
}

CircleResponse _joinedCircle(String id, String name) => CircleResponse(
      id: id,
      name: name,
      inviteCode: 'HLQ-7X2K',
      inviteLink: 'https://halaqaty.app/join/HLQ-7X2K',
      createdAt: DateTime.utc(2026, 8, 1),
    );

CircleDiscoveryController _controller(_StubCircleApiClient apiClient) {
  return CircleDiscoveryController(
    apiClient: apiClient,
    loadFirebaseIdToken: () async => 'firebase-token',
    readAuthState: () => const AuthState(sessionId: 'session-id'),
    logout: () async {},
  );
}

Widget _build(Widget child, CircleDiscoveryController controller,
    {TextScaler? textScaler, TextDirection direction = TextDirection.rtl}) {
  return ProviderScope(
    overrides: [
      authControllerProvider.overrideWith((_) => StubAuthNotifier()),
      circleDiscoveryControllerProvider.overrideWith((_) => controller),
      circleDetailProvider('circle-member').overrideWith(
        (_) => Future.value(_joinedCircle('circle-member', 'حلقتي')),
      ),
    ],
    child: MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: textScaler),
        child: child!,
      ),
      home: Directionality(textDirection: direction, child: child),
    ),
  );
}

CreateCircleController _createController(_StubCircleApiClient apiClient) {
  return CreateCircleController(
    apiClient: apiClient,
    loadFirebaseIdToken: () async => 'firebase-token',
    readAuthState: () => const AuthState(sessionId: 'session-id'),
    logout: () async {},
  );
}

/// Themed variant for entry-point tests that assert real 48dp targets.
Widget _buildThemed(
  Widget child,
  CircleDiscoveryController controller, {
  CreateCircleController? createController,
}) {
  return ProviderScope(
    overrides: [
      authControllerProvider.overrideWith((_) => StubAuthNotifier()),
      circleDiscoveryControllerProvider.overrideWith((_) => controller),
      circleDetailProvider('circle-member').overrideWith(
        (_) => Future.value(_joinedCircle('circle-member', 'حلقتي')),
      ),
      circleDetailProvider('circle-public').overrideWith(
        (_) => Future.value(_joinedCircle('circle-public', 'حلقة النور')),
      ),
      circleDetailProvider('circle-1').overrideWith(
        (_) => Future.value(_joinedCircle('circle-1', 'حلقة جديدة')),
      ),
      if (createController != null)
        createCircleControllerProvider.overrideWith((_) => createController),
    ],
    child: MaterialApp(
      theme: halaqatyLightTheme(),
      home: Directionality(textDirection: TextDirection.rtl, child: child),
    ),
  );
}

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

Future<void> _submitInvite(WidgetTester tester, String input) async {
  await tester.enterText(find.byKey(const Key('circleInviteField')), input);
  await tester.tap(find.byKey(const Key('circleInviteSubmitButton')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('confirmCircleJoinButton')));
  await tester.pumpAndSettle();
}

void main() {
  for (final direction in TextDirection.values) {
    testWidgets('circle tabs fit at 320dp and 200 percent $direction',
        (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(_build(
          const CircleDiscoveryScreen(), _controller(_StubCircleApiClient()),
          textScaler: const TextScaler.linear(2), direction: direction));
      await tester.pumpAndSettle();
      for (final entry in [
        (
          key: 'circleTabMyCircles',
          label: direction == TextDirection.rtl ? 'حلقاتي' : 'My circles'
        ),
        (
          key: 'circleTabDiscover',
          label: direction == TextDirection.rtl ? 'اكتشاف' : 'Discover'
        ),
      ]) {
        final tab = find.byKey(Key(entry.key));
        final label =
            find.descendant(of: tab, matching: find.text(entry.label));
        expect(tester.getSize(tab).height, greaterThanOrEqualTo(48));
        final tabRect = tester.getRect(tab);
        final textRect = tester.getRect(label);
        expect(find.ancestor(of: label, matching: find.byType(FittedBox)),
            findsWidgets);
        expect(tabRect.contains(textRect.topLeft), isTrue);
        expect(tabRect.contains(textRect.bottomRight - const Offset(.01, .01)),
            isTrue);
        expect(tester.getSemantics(tab).label, contains(entry.label));
      }
      semantics.dispose();
    });
  }
  for (final direction in TextDirection.values) {
    testWidgets('search fits with keyboard at 320dp $direction',
        (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(_build(
          const CircleDiscoveryScreen(), _controller(_StubCircleApiClient()),
          textScaler: const TextScaler.linear(2), direction: direction));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('circleDiscoverySearchField')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
          tester.getSemantics(find.byType(EditableText)).label,
          contains(direction == TextDirection.rtl
              ? 'ابحث عن حلقة عامة'
              : 'Search public circles'));
      semantics.dispose();
    });
  }

  test('pending public join blocks concurrent public and invite joins',
      () async {
    final api = _StubCircleApiClient()..joinCompleter = Completer();
    final controller = _controller(api);
    final first = controller.joinPublic(_publicCircle);
    final duplicate = controller.joinPublic(_publicCircle);
    final invite = controller.joinInvite('HLQ-7X2K');
    await Future<void>.delayed(Duration.zero);
    expect(api.joinCalls, 1);
    api.joinCompleter!.complete(_joinedCircle('circle-public', 'Circle'));
    await Future.wait([first, duplicate, invite]);
    controller.dispose();
  });

  test('public failure remains available after a list refresh', () async {
    final api = _StubCircleApiClient()..joinCompleter = Completer();
    final controller = _controller(api);
    final pending = controller.joinPublic(_publicCircle);
    await Future<void>.delayed(Duration.zero);
    api.joinCompleter!.completeError(DioException(
      requestOptions: RequestOptions(path: '/join'),
      type: DioExceptionType.connectionError,
    ));
    final result = await pending;
    await controller.discover();
    expect(result?.failure, CircleJoinFailure.network);
    controller.dispose();
  });

  testWidgets('cancelling join preserves an unrelated notice', (tester) async {
    await tester.pumpWidget(_build(
        const CircleDiscoveryScreen(), _controller(_StubCircleApiClient())));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('circleTabDiscover')));
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(CircleDiscoveryScreen));
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content: Text('Unrelated notice'),
      duration: Duration(minutes: 1),
    ));
    await tester.pumpAndSettle();
    tester
        .widget<FilledButton>(find.byKey(const Key('joinCircle-circle-public')))
        .onPressed!();
    await tester.pumpAndSettle();
    await tester.tap(find.text('إلغاء').last);
    await tester.pumpAndSettle();
    expect(find.text('Unrelated notice'), findsOneWidget);
  });

  testWidgets('public join failure fits at 320 width and 200 percent text',
      (tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = _StubCircleApiClient()
      ..joinError = DioException(
        requestOptions: RequestOptions(path: '/join'),
        type: DioExceptionType.connectionError,
      );
    await tester.pumpWidget(_build(
        const CircleDiscoveryScreen(), _controller(api),
        textScaler: const TextScaler.linear(2)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('circleTabDiscover')));
    await tester.pumpAndSettle();
    await tester
        .ensureVisible(find.byKey(const Key('joinCircle-circle-public')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('joinCircle-circle-public')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirmCircleJoinButton')));
    await tester.pumpAndSettle();
    expect(find.text('تعذر الاتصال. حاول مرة أخرى'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('refresh clears displayed join failure', (tester) async {
    final api = _StubCircleApiClient()
      ..joinError = DioException(
          requestOptions: RequestOptions(path: '/join'),
          type: DioExceptionType.connectionError);
    await tester
        .pumpWidget(_build(const CircleDiscoveryScreen(), _controller(api)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('circleTabDiscover')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('joinCircle-circle-public')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirmCircleJoinButton')));
    await tester.pumpAndSettle();
    expect(find.text('تعذر الاتصال. حاول مرة أخرى'), findsOneWidget);
    await tester
        .widgetList<RefreshIndicator>(find.byType(RefreshIndicator))
        .first
        .onRefresh();
    await tester.pumpAndSettle();
    expect(find.text('تعذر الاتصال. حاول مرة أخرى'), findsNothing);
  });

  testWidgets('switching tabs clears public join feedback', (tester) async {
    final api = _StubCircleApiClient()
      ..joinError = DioException(
        requestOptions: RequestOptions(path: '/join'),
        type: DioExceptionType.connectionError,
      );
    await tester
        .pumpWidget(_build(const CircleDiscoveryScreen(), _controller(api)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('circleTabDiscover')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('joinCircle-circle-public')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirmCircleJoinButton')));
    await tester.pumpAndSettle();
    expect(find.text('تعذر الاتصال. حاول مرة أخرى'), findsOneWidget);
    await tester.tap(find.byKey(const Key('circleTabMyCircles')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('circleTabDiscover')));
    await tester.pumpAndSettle();
    expect(find.text('تعذر الاتصال. حاول مرة أخرى'), findsNothing);
  });

  for (final action in ['selected tab', 'search']) {
    testWidgets('pending join respects $action', (tester) async {
      final api = _StubCircleApiClient()..joinCompleter = Completer();
      await tester
          .pumpWidget(_build(const CircleDiscoveryScreen(), _controller(api)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('circleTabDiscover')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('joinCircle-circle-public')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirmCircleJoinButton')));
      await tester.pump();
      if (action == 'selected tab') {
        await tester.tap(find.byKey(const Key('circleTabDiscover')));
      } else {
        await tester.enterText(
            find.byKey(const Key('circleDiscoverySearchField')), 'other');
        await tester.testTextInput.receiveAction(TextInputAction.search);
      }
      await tester.pump(const Duration(milliseconds: 400));
      api.joinCompleter!.complete(_joinedCircle('circle-public', 'Circle'));
      await tester.pumpAndSettle();
      expect(find.byType(CircleDetailScreen),
          action == 'selected tab' ? findsOneWidget : findsNothing);
    });
  }

  testWidgets('rapid confirmation taps submit only once', (tester) async {
    final api = _StubCircleApiClient()..joinCompleter = Completer();
    await tester
        .pumpWidget(_build(const CircleDiscoveryScreen(), _controller(api)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('circleTabDiscover')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('joinCircle-circle-public')));
    await tester.pumpAndSettle();
    final button = tester
        .widget<FilledButton>(find.byKey(const Key('confirmCircleJoinButton')));
    button.onPressed!();
    button.onPressed!();
    await tester.pump();
    expect(api.joinCalls, 1);
    api.joinCompleter!.complete(_joinedCircle('circle-public', 'Circle'));
    await tester.pumpAndSettle();
    expect(find.byType(CircleDetailScreen), findsOneWidget);
  });

  testWidgets('pending public failure does not leak into a later route',
      (tester) async {
    final api = _StubCircleApiClient()..joinCompleter = Completer();
    await tester
        .pumpWidget(_build(const CircleDiscoveryScreen(), _controller(api)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('circleTabDiscover')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('joinCircle-circle-public')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirmCircleJoinButton')));
    await tester.pump();
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(
        MaterialPageRoute<void>(builder: (_) => const CircleJoinScreen()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    api.joinCompleter!.completeError(DioException(
      requestOptions: RequestOptions(path: '/join'),
      type: DioExceptionType.connectionError,
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('circleJoinError')), findsNothing);
    navigator.pop();
    await tester.pumpAndSettle();
    expect(find.text('تعذر الاتصال. حاول مرة أخرى'), findsNothing);
  });

  for (final rtl in [true, false]) {
    testWidgets('public join failure is visible and retry succeeds ($rtl)',
        (tester) async {
      final api = _StubCircleApiClient()
        ..joinError = DioException(
          requestOptions: RequestOptions(path: '/join'),
          type: DioExceptionType.connectionError,
        );
      await tester.pumpWidget(_build(
          const CircleDiscoveryScreen(), _controller(api),
          direction: rtl ? TextDirection.rtl : TextDirection.ltr));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('circleTabDiscover')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('joinCircle-circle-public')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirmCircleJoinButton')));
      await tester.pumpAndSettle();
      expect(
          find.text(rtl
              ? 'تعذر الاتصال. حاول مرة أخرى'
              : 'Unable to connect. Try again'),
          findsOneWidget);
      expect(find.byType(CircleDetailScreen), findsNothing);
      api.joinError = null;
      await tester
          .ensureVisible(find.byKey(const Key('joinCircle-circle-public')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('joinCircle-circle-public')));
      await tester.pumpAndSettle();
      expect(
          find.text(rtl
              ? 'تعذر الاتصال. حاول مرة أخرى'
              : 'Unable to connect. Try again'),
          findsNothing);
      await tester.tap(find.byKey(const Key('confirmCircleJoinButton')));
      await tester.pumpAndSettle();
      expect(find.byType(CircleDetailScreen), findsOneWidget);
    });

    testWidgets(
        'public join missing circle does not report invalid invite ($rtl)',
        (tester) async {
      final request = RequestOptions(path: '/circles/public');
      final api = _StubCircleApiClient()
        ..joinError = DioException(
          requestOptions: request,
          response: Response(requestOptions: request, statusCode: 404),
        );
      await tester.pumpWidget(_build(
          const CircleDiscoveryScreen(), _controller(api),
          direction: rtl ? TextDirection.rtl : TextDirection.ltr));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('circleTabDiscover')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('joinCircle-circle-public')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirmCircleJoinButton')));
      await tester.pumpAndSettle();
      expect(
          find.text(rtl
              ? 'هذه الحلقة لم تعد متاحة'
              : 'This circle is no longer available'),
          findsOneWidget);
      expect(
          find.text(
              rtl ? 'رابط الدعوة غير صالح' : 'The invite link is invalid'),
          findsNothing);
    });

    testWidgets(
        'public join already-member is reported without false failure ($rtl)',
        (tester) async {
      final api = _StubCircleApiClient()
        ..joinError = _conflict('user is already a circle member');
      await tester.pumpWidget(_build(
          const CircleDiscoveryScreen(), _controller(api),
          direction: rtl ? TextDirection.rtl : TextDirection.ltr));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('circleTabDiscover')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('joinCircle-circle-public')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirmCircleJoinButton')));
      await tester.pumpAndSettle();
      expect(
          find.text(rtl
              ? 'أنت عضو في هذه الحلقة بالفعل'
              : 'You are already a member'),
          findsOneWidget);
      expect(find.byType(CircleDetailScreen), findsNothing);
    });
  }
  testWidgets('long public circle name remains readable at large text',
      (tester) async {
    const name = 'حلقة طويلة لتعليم تلاوة القرآن الكريم ومراجعته';
    final apiClient = _StubCircleApiClient()
      ..discovered = [
        CircleSummary(
          id: 'long-name',
          name: name,
          description: null,
          maxCapacity: 20,
          genderRestriction: 'unspecified',
          language: 'ar',
          createdAt: DateTime.utc(2026),
        )
      ];
    await tester.binding.setSurfaceSize(const Size(320, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_build(
        const CircleDiscoveryScreen(), _controller(apiClient),
        textScaler: const TextScaler.linear(2)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('circleTabDiscover')));
    await tester.pumpAndSettle();
    final paragraph = tester.renderObject<RenderParagraph>(find.text(name));
    expect(paragraph.didExceedMaxLines, isFalse);
    final card =
        find.ancestor(of: find.text(name), matching: find.byType(Card)).first;
    expect(tester.getRect(card).contains(tester.getBottomLeft(find.text(name))),
        isTrue);
    final join = find.byKey(const Key('joinCircle-long-name'));
    await tester.ensureVisible(join);
    await tester.pumpAndSettle();
    expect(join.hitTestable(), findsOneWidget);
    await tester.tap(join);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('confirmCircleJoinButton')), findsOneWidget);
  });
  testWidgets('joined circle name wraps and its card remains reachable',
      (tester) async {
    const name = 'حلقة طويلة لتعليم تلاوة القرآن الكريم ومراجعته';
    final api = _StubCircleApiClient()
      ..memberships = [
        CircleSummary(
          id: 'long-name',
          name: name,
          description: null,
          maxCapacity: 20,
          genderRestriction: 'unspecified',
          language: 'ar',
          createdAt: DateTime.utc(2026),
        )
      ];
    await tester.binding.setSurfaceSize(const Size(320, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_build(
        const CircleDiscoveryScreen(), _controller(api),
        textScaler: const TextScaler.linear(2)));
    await tester.pumpAndSettle();
    final title = find.text(name);
    expect(
        tester.renderObject<RenderParagraph>(title).didExceedMaxLines, isFalse);
    final tile = find.byKey(const Key('openCircle-long-name'));
    expect(tester.getRect(tile).contains(tester.getBottomLeft(title)), isTrue);
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    expect(tile.hitTestable(), findsOneWidget);
  });
  testWidgets('CircleDiscoveryScreen: tab indicator has space above actions',
      (tester) async {
    await tester.pumpWidget(_buildThemed(
        const CircleDiscoveryScreen(), _controller(_StubCircleApiClient())));
    await tester.pumpAndSettle();
    final tabBottom = tester.getBottomLeft(find.byType(TabBar)).dy;
    final buttonTop =
        tester.getTopLeft(find.byKey(const Key('openCreateCircleButton'))).dy;
    expect(buttonTop, greaterThan(tabBottom));
  });

  testWidgets('CircleDiscoveryScreen: renders redacted RTL public cards',
      (tester) async {
    final apiClient = _StubCircleApiClient();
    final semantics = tester.ensureSemantics();

    await tester.pumpWidget(
      _build(const CircleDiscoveryScreen(), _controller(apiClient)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('circleTabDiscover')));
    await tester.pumpAndSettle();

    expect(find.text('حلقة النور'), findsOneWidget);
    expect(find.text('حفظ القرآن'), findsOneWidget);
    expect(find.text('السعة: 20'), findsOneWidget);
    expect(find.bySemanticsLabel('حلقة عامة: حلقة النور'), findsOneWidget);
    expect(find.textContaining('HLQ-'), findsNothing);
    expect(find.textContaining('خاصة'), findsNothing);
    expect(find.textContaining('عضو'), findsNothing);
    semantics.dispose();
  });

  testWidgets('CircleDiscoveryScreen: shows loading and join confirmation',
      (tester) async {
    final completer = Completer<CircleDiscoveryPage>();
    final apiClient = _StubCircleApiClient(discoveryCompleter: completer);
    await tester.pumpWidget(
      _buildThemed(const CircleDiscoveryScreen(), _controller(apiClient)),
    );
    await tester.pump();

    expect(find.byKey(const Key('circleDiscoveryLoading')), findsOneWidget);
    expect(find.byType(HalaqatyLoading), findsOneWidget);
    completer.complete(CircleDiscoveryPage(circles: [_publicCircle]));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('circleTabDiscover')));
    await tester.pumpAndSettle();

    await tester
        .ensureVisible(find.byKey(const Key('joinCircle-circle-public')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('joinCircle-circle-public')));
    await tester.pumpAndSettle();
    expect(find.text('هل تريد الانضمام إلى حلقة النور؟'), findsOneWidget);

    await tester.tap(find.byKey(const Key('confirmCircleJoinButton')));
    await tester.pumpAndSettle();
    expect(apiClient.joinedCircleId, 'circle-public');
    // Join success is retained in context: the joined circle itself is shown
    // (FR-008), not a transient snackbar.
    expect(find.byType(CircleDetailScreen), findsOneWidget);
    expect(find.text('تم الانضمام إلى الحلقة'), findsNothing);
  });

  testWidgets(
      'CircleDiscoveryScreen: shows public discovery recovery while keeping joined circles',
      (tester) async {
    final apiClient = _StubCircleApiClient()
      ..memberships = [_memberCircle]
      ..discoveryError = DioException(
        requestOptions: RequestOptions(path: '/circles/discover'),
        type: DioExceptionType.connectionError,
      );

    await tester.pumpWidget(
      _build(const CircleDiscoveryScreen(), _controller(apiClient)),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('openCircle-circle-member')), findsOneWidget);
    await tester.tap(find.byKey(const Key('circleTabDiscover')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('circleLoadError')), findsOneWidget);
    expect(find.byKey(const Key('circleLoadRetry')), findsOneWidget);
    expect(find.text('No public circles'), findsNothing);
    await tester.tap(find.byKey(const Key('circleTabMyCircles')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('openCircle-circle-member')), findsOneWidget);
    expect(find.byKey(const Key('circleLoadError')), findsNothing);
  });

  testWidgets(
      'CircleDiscoveryScreen: keeps joined-list failure when public discovery succeeds',
      (tester) async {
    final apiClient = _StubCircleApiClient()
      ..membershipsError = DioException(
        requestOptions: RequestOptions(path: '/circles'),
        type: DioExceptionType.connectionError,
      )
      ..discovered = [_publicCircle];

    await tester.pumpWidget(
      _build(const CircleDiscoveryScreen(), _controller(apiClient)),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('circleLoadError')), findsOneWidget);
    expect(find.byKey(const Key('circleLoadRetry')), findsOneWidget);
    expect(find.byKey(const Key('joinCircle-circle-public')), findsNothing);
    await tester.tap(find.byKey(const Key('circleTabDiscover')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('joinCircle-circle-public')), findsOneWidget);
    expect(find.byKey(const Key('circleLoadError')), findsNothing);
    await tester.tap(find.byKey(const Key('circleTabMyCircles')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('circleLoadError')), findsOneWidget);
  });

  testWidgets(
      'CircleDiscoveryScreen: tabs switch between joined and public lists',
      (tester) async {
    final apiClient = _StubCircleApiClient()
      ..memberships = [_memberCircle]
      ..discovered = [_publicCircle];

    await tester.pumpWidget(
      _buildThemed(const CircleDiscoveryScreen(), _controller(apiClient)),
    );
    await tester.pumpAndSettle();

    final myCirclesTab = find.byKey(const Key('circleTabMyCircles'));
    final discoverTab = find.byKey(const Key('circleTabDiscover'));
    expect(tester.getSize(myCirclesTab).height, greaterThanOrEqualTo(48));
    expect(tester.getSize(discoverTab).height, greaterThanOrEqualTo(48));
    expect(find.byKey(const Key('openCircle-circle-member')), findsOneWidget);
    expect(find.byKey(const Key('joinCircle-circle-public')), findsNothing);
    expect(find.byKey(const Key('openCreateCircleButton')), findsOneWidget);
    expect(find.byKey(const Key('openInviteJoinButton')), findsOneWidget);

    await tester.tap(discoverTab);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('openCircle-circle-member')), findsNothing);
    expect(find.byKey(const Key('joinCircle-circle-public')), findsOneWidget);
    expect(find.byKey(const Key('openCreateCircleButton')), findsOneWidget);
    expect(find.byKey(const Key('openInviteJoinButton')), findsOneWidget);
  });

  testWidgets(
      'CircleJoinScreen: a successful invite join returns to discovery with '
      'the joined circle visible', (tester) async {
    final apiClient = _StubCircleApiClient();
    await tester.pumpWidget(
      _buildThemed(const CircleDiscoveryScreen(), _controller(apiClient)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('openInviteJoinButton')));
    await tester.pumpAndSettle();
    await _submitInvite(tester, 'HLQ-7X2K');

    expect(apiClient.joinedInviteCode, 'HLQ-7X2K');
    expect(find.byType(CircleJoinScreen), findsNothing);
    expect(find.byType(CircleDiscoveryScreen), findsOneWidget);
    expect(find.byKey(const Key('openCircle-circle-private')), findsOneWidget);
    expect(find.text('تم الانضمام إلى الحلقة'), findsNothing);
  });

  testWidgets('CircleJoinScreen: accepts a new 12-symbol invite code',
      (tester) async {
    final apiClient = _StubCircleApiClient();
    await tester.pumpWidget(
      _buildThemed(const CircleDiscoveryScreen(), _controller(apiClient)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('openInviteJoinButton')));
    await tester.pumpAndSettle();
    await _submitInvite(tester, 'HLQ-7X2KABCDEFGH');

    expect(apiClient.joinedInviteCode, 'HLQ-7X2KABCDEFGH');
    expect(find.text('رابط الدعوة غير صالح'), findsNothing);
  });

  testWidgets('CircleDiscoveryScreen: does not repeat joined circles publicly',
      (tester) async {
    final apiClient = _StubCircleApiClient()
      ..memberships = [_memberCircle]
      ..discovered = [_memberCircle, _publicCircle];

    await tester.pumpWidget(
      _build(const CircleDiscoveryScreen(), _controller(apiClient)),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('openCircle-circle-member')), findsOneWidget);
    expect(find.byKey(const Key('joinCircle-circle-member')), findsNothing);
    await tester.tap(find.byKey(const Key('circleTabDiscover')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('joinCircle-circle-public')), findsOneWidget);
    expect(find.byIcon(Icons.auto_stories), findsOneWidget);
  });

  testWidgets('CircleDiscoveryScreen: opens an authenticated member circle',
      (tester) async {
    final apiClient = _StubCircleApiClient()..memberships = [_memberCircle];
    await tester.pumpWidget(
      _build(const CircleDiscoveryScreen(), _controller(apiClient)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('openCircle-circle-member')));
    await tester.pumpAndSettle();

    expect(find.byType(CircleDetailScreen), findsOneWidget);
  });

  testWidgets(
      'CircleDiscoveryScreen: create entry opens CreateCircleScreen '
      '(Circles → Create, tap 2 of 3)', (tester) async {
    final apiClient = _StubCircleApiClient();
    await tester.pumpWidget(
      _buildThemed(
        const CircleDiscoveryScreen(),
        _controller(apiClient),
        createController: _createController(apiClient),
      ),
    );
    await tester.pumpAndSettle();

    final createEntry = find.byKey(const Key('openCreateCircleButton'));
    expect(createEntry, findsOneWidget);
    expect(tester.getSize(createEntry).height, greaterThanOrEqualTo(48));

    await tester.tap(createEntry);
    await tester.pumpAndSettle();

    expect(find.byType(CreateCircleScreen), findsOneWidget);
    expect(find.byKey(const Key('createCircleNameField')), findsOneWidget);
    expect(find.byKey(const Key('createCircleSubmitButton')), findsOneWidget);
  });

  testWidgets('CircleDiscoveryScreen: a created circle opens its detail screen',
      (tester) async {
    final apiClient = _StubCircleApiClient();
    await tester.pumpWidget(
      _buildThemed(
        const CircleDiscoveryScreen(),
        _controller(apiClient),
        createController: _createController(apiClient),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('openCreateCircleButton')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('createCircleNameField')),
      'حلقة جديدة',
    );
    // Unfocus first: the focused name field pulls the scroll back to the top
    // and the submit tap misses the 800x600 test surface.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .jumpTo(
          tester
              .state<ScrollableState>(find.byType(Scrollable).first)
              .position
              .maxScrollExtent,
        );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('createCircleSubmitButton')));
    await tester.pumpAndSettle();

    expect(find.byType(CircleDetailScreen), findsOneWidget);
  });

  testWidgets(
      'CircleDiscoveryScreen: invite entry opens CircleJoinScreen '
      '(within the 4-tap invite budget)', (tester) async {
    final apiClient = _StubCircleApiClient();
    await tester.pumpWidget(
      _buildThemed(
        const CircleDiscoveryScreen(),
        _controller(apiClient),
        createController: _createController(apiClient),
      ),
    );
    await tester.pumpAndSettle();

    final inviteEntry = find.byKey(const Key('openInviteJoinButton'));
    expect(tester.getSize(inviteEntry).height, greaterThanOrEqualTo(48));

    await tester.tap(inviteEntry);
    await tester.pumpAndSettle();

    expect(find.byType(CircleJoinScreen), findsOneWidget);
    expect(find.byKey(const Key('circleInviteField')), findsOneWidget);
  });

  testWidgets('CircleJoinScreen: rejects invalid invite before the API call',
      (tester) async {
    final apiClient = _StubCircleApiClient();
    await tester.pumpWidget(
      _build(const CircleJoinScreen(), _controller(apiClient)),
    );

    await tester.enterText(
      find.byKey(const Key('circleInviteField')),
      'https://halaqaty.app/join/not-valid',
    );
    await tester.tap(find.byKey(const Key('circleInviteSubmitButton')));
    await tester.pump();

    expect(find.text('رابط الدعوة غير صالح'), findsOneWidget);
    expect(apiClient.joinedInviteCode, isNull);
  });

  for (final errorCase in <(String, String)>[
    ('user is already a circle member', 'أنت عضو في هذه الحلقة بالفعل'),
    ('circle has reached its maximum capacity', 'الحلقة مكتملة السعة'),
    ('circle is archived', 'هذه الحلقة مؤرشفة ومتاحة للقراءة فقط'),
    (
      'user has reached the maximum of 10 circles',
      'لا يمكنك الانضمام إلى أكثر من 10 حلقات',
    ),
  ]) {
    testWidgets('CircleJoinScreen: shows the ${errorCase.$1} state',
        (tester) async {
      final apiClient = _StubCircleApiClient()
        ..joinError = _conflict(errorCase.$1);
      await tester.pumpWidget(
        _build(const CircleJoinScreen(), _controller(apiClient)),
      );

      await _submitInvite(tester, 'HLQ-7X2K');

      expect(find.text(errorCase.$2), findsOneWidget);
    });
  }

  group('ADR-039 join approval', () {
    testWidgets('an approval circle sends a request and shows it waiting',
        (tester) async {
      final apiClient = _StubCircleApiClient()
        ..discovered = [_approvalCircle]
        ..requestOnJoin = _waiting('circle-approval', 'حلقة الفجر');
      await tester.pumpWidget(
        _buildThemed(const CircleDiscoveryScreen(), _controller(apiClient)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('circleTabDiscover')));
      await tester.pumpAndSettle();

      final join = find.byKey(const Key('joinCircle-circle-approval'));
      expect(find.descendant(of: join, matching: find.text('اطلب الانضمام')),
          findsOneWidget);
      await tester.tap(join);
      await tester.pumpAndSettle();
      expect(find.textContaining('سيصل طلبك'), findsOneWidget);
      await tester.tap(find.byKey(const Key('confirmCircleJoinButton')));
      await tester.pumpAndSettle();

      expect(apiClient.joinedCircleId, 'circle-approval');
      expect(find.byType(CircleDetailScreen), findsNothing);
      expect(find.byKey(const Key('joinRequestWaiting-circle-approval')),
          findsOneWidget);
      expect(join, findsNothing);

      await tester.tap(find.byKey(const Key('circleTabMyCircles')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('myJoinRequest-circle-approval')),
          findsOneWidget);
      expect(find.text('طلبك في انتظار الموافقة'), findsWidgets);
    });

    testWidgets(
        'a request already waiting shows after a restart and can be '
        'withdrawn', (tester) async {
      final apiClient = _StubCircleApiClient()
        ..discovered = [_approvalCircle]
        ..myRequests = [_waiting('circle-approval', 'حلقة الفجر')];
      await tester.pumpWidget(
        _buildThemed(const CircleDiscoveryScreen(), _controller(apiClient)),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('myJoinRequest-circle-approval')),
          findsOneWidget);
      await tester
          .tap(find.byKey(const Key('cancelJoinRequest-circle-approval')));
      await tester.pumpAndSettle();

      expect(apiClient.cancelledRequestCircleIds, ['circle-approval']);
      expect(
          find.byKey(const Key('myJoinRequest-circle-approval')), findsNothing);
      await tester.tap(find.byKey(const Key('circleTabDiscover')));
      await tester.pumpAndSettle();
      expect(
          find.byKey(const Key('joinCircle-circle-approval')), findsOneWidget);
    });

    testWidgets(
        'withdrawing a request that was already accepted shows the '
        'circle', (tester) async {
      final apiClient = _StubCircleApiClient()
        ..myRequests = [_waiting('circle-member', 'حلقتي')]
        ..cancelError = DioException(
          requestOptions: RequestOptions(path: '/mine'),
          response: Response<Map<String, dynamic>>(
            requestOptions: RequestOptions(path: '/mine'),
            statusCode: 404,
            data: const {
              'error': {'code': 'ERR_NOT_FOUND', 'message': 'not found'},
            },
          ),
        );
      await tester.pumpWidget(
        _buildThemed(const CircleDiscoveryScreen(), _controller(apiClient)),
      );
      await tester.pumpAndSettle();
      // Accepted meanwhile: the next load of My circles has it.
      apiClient.memberships = [_memberCircle];
      await tester
          .tap(find.byKey(const Key('cancelJoinRequest-circle-member')));
      await tester.pumpAndSettle();

      expect(find.text('تمت الإجابة على هذا الطلب بالفعل'), findsOneWidget);
      expect(
          find.byKey(const Key('myJoinRequest-circle-member')), findsNothing);
      expect(find.byKey(const Key('openCircle-circle-member')), findsOneWidget);
    });

    testWidgets('loading My circles drops a request that became a membership',
        (tester) async {
      final apiClient = _StubCircleApiClient()
        ..myRequests = [_waiting('circle-member', 'حلقتي')];
      final controller = _controller(apiClient);
      await controller.loadMyJoinRequests();
      apiClient.memberships = [_memberCircle];
      await controller.loadMyCircles();

      expect(controller.state.myJoinRequests, isEmpty);
      controller.dispose();
    });

    testWidgets('an invite link to an approval circle returns with the request',
        (tester) async {
      final apiClient = _StubCircleApiClient()
        ..requestOnJoin = _waiting('circle-private', 'حلقة خاصة');
      await tester.pumpWidget(
        _buildThemed(const CircleDiscoveryScreen(), _controller(apiClient)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('openInviteJoinButton')));
      await tester.pumpAndSettle();
      await _submitInvite(tester, 'HLQ-7X2K');

      expect(find.byType(CircleJoinScreen), findsNothing);
      expect(find.byKey(const Key('myJoinRequest-circle-private')),
          findsOneWidget);
    });

    testWidgets('asking again too soon says when it is allowed',
        (tester) async {
      final apiClient = _StubCircleApiClient()
        ..joinError = DioException(
          requestOptions: RequestOptions(path: '/circles/join'),
          response: Response<Map<String, dynamic>>(
            requestOptions: RequestOptions(path: '/circles/join'),
            statusCode: 409,
            data: const {
              'error': {
                'code': 'ERR_JOIN_REQUEST_TOO_SOON',
                'message':
                    'you may ask to join this circle again 24 hours after the answer',
              },
            },
          ),
        );
      await tester.pumpWidget(
          _buildThemed(const CircleJoinScreen(), _controller(apiClient)));
      await _submitInvite(tester, 'HLQ-7X2K');

      expect(find.text('يمكنك الطلب مرة أخرى بعد 24 ساعة من الرد'),
          findsOneWidget);
    });
  });
}
