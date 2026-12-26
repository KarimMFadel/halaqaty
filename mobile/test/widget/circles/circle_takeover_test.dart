import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_detail_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_ui_labels.dart';

import '../../helpers/stub_auth_notifier.dart';

/// The server state the fake answers with: the circle reopens on a takeover.
class _FakeCircleApi extends CircleApiClient {
  _FakeCircleApi() : super(Dio());

  /// Set to refuse the next takeover with this error code.
  String? errorOnNextTakeover;
  int status = 409;

  /// Set to keep the takeover waiting until it is completed.
  Completer<void>? hold;
  final takeovers = <String>[];
  var archived = true;

  CircleResponse circle() => CircleResponse(
        id: 'circle-1',
        name: 'حلقة النور',
        inviteCode: 'HLQ-7X2K',
        inviteLink: 'https://halaqaty.app/join/HLQ-7X2K',
        createdAt: DateTime.utc(2026, 8, 1),
        isArchived: archived,
        canTakeOver: archived,
      );

  @override
  Future<CircleResponse> takeOverCircle({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
  }) async {
    takeovers.add(circleId);
    await hold?.future;
    final errorCode = errorOnNextTakeover;
    if (errorCode != null) {
      final options = RequestOptions(path: '/circles/$circleId/takeover');
      throw DioException(
        requestOptions: options,
        response: Response(
          requestOptions: options,
          statusCode: status,
          data: {
            'error': {'code': errorCode, 'message': 'conflict'},
          },
        ),
      );
    }
    archived = false;
    return circle();
  }

  /// Someone else took the circle over first.
  void lostTheRace() {
    errorOnNextTakeover = 'ERR_CIRCLE_TAKEOVER_UNAVAILABLE';
    archived = false;
  }
}

Widget _app(_FakeCircleApi api, TextDirection direction,
        {bool canTakeOver = true, List<String>? logouts}) =>
    ProviderScope(
      overrides: [
        circleCredentialsProvider.overrideWith(
          (_) => () => Future.value((token: 'token', sessionId: 'session')),
        ),
        circleApiClientProvider.overrideWithValue(api),
        if (logouts != null)
          circleSessionLogoutProvider
              .overrideWithValue(() async => logouts.add('logout')),
        circleDetailProvider('circle-1').overrideWith((_) async {
          final circle = api.circle();
          return canTakeOver
              ? circle
              : CircleResponse(
                  id: circle.id,
                  name: circle.name,
                  inviteCode: circle.inviteCode,
                  inviteLink: circle.inviteLink,
                  createdAt: circle.createdAt,
                  isArchived: true,
                );
        }),
        circleMembersProvider('circle-1').overrideWith(
          (_) => Future.value([
            CircleMember(
              userId: 'me',
              displayName: 'سارة',
              role: CircleRole.supervisor,
              joinedAt: DateTime.utc(2026, 8, 1),
            ),
          ]),
        ),
      ],
      child: MaterialApp(
        builder: (_, child) =>
            Directionality(textDirection: direction, child: child!),
        home:
            const CircleDetailScreen(circleId: 'circle-1', currentUserId: 'me'),
      ),
    );

Future<void> _open(WidgetTester tester, Widget app) async {
  tester.view.physicalSize = const Size(900, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(app);
  await tester.pumpAndSettle();
}

Future<void> _takeOver(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('takeOverCircle')));
  await tester.pumpAndSettle();
  expect(find.byKey(const Key('takeOverCircleDialog')), findsOneWidget);
  await tester.tap(find.byKey(const Key('confirmTakeOverCircle')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the route a notice opens shows the takeover', (tester) async {
    final api = _FakeCircleApi();
    final router = GoRouter(
        initialLocation: circleDetailPath('circle-1'),
        routes: [circleDetailRoute()]);
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authControllerProvider.overrideWith((_) => StubAuthNotifier()),
        circleCredentialsProvider.overrideWith(
          (_) => () => Future.value((token: 'token', sessionId: 'session')),
        ),
        circleApiClientProvider.overrideWithValue(api),
        circleDetailProvider('circle-1')
            .overrideWith((_) async => api.circle()),
      ],
      child: MaterialApp.router(routerConfig: router),
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('takeOverCircle')), findsOneWidget);
  });

  for (final (direction, button, done, gone) in [
    (
      TextDirection.rtl,
      CircleDetailLabels.takeOverAr,
      CircleDetailLabels.tookOverAr,
      CircleDetailLabels.takeOverGoneAr
    ),
    (
      TextDirection.ltr,
      CircleDetailLabels.takeOverEn,
      CircleDetailLabels.tookOverEn,
      CircleDetailLabels.takeOverGoneEn
    ),
  ]) {
    group('take over an archived circle (${direction.name})', () {
      testWidgets('staff take it over and the circle opens again',
          (tester) async {
        final api = _FakeCircleApi();
        await _open(tester, _app(api, direction));
        expect(find.text(button), findsOneWidget);

        await _takeOver(tester);

        expect(api.takeovers, ['circle-1']);
        expect(find.text(done), findsOneWidget);
        expect(find.byKey(const Key('takeOverCircle')), findsNothing);
        expect(find.byKey(const Key('circleArchivedBanner')), findsNothing);
      });

      testWidgets('a refusal says someone else took it over', (tester) async {
        final api = _FakeCircleApi();
        await _open(tester, _app(api, direction));
        api.lostTheRace();

        await _takeOver(tester);

        expect(find.text(gone), findsOneWidget);
        expect(find.byKey(const Key('takeOverCircle')), findsNothing,
            reason: 'the screen reloads and shows the circle as it is now');
      });

      testWidgets('a server failure says so and keeps the button',
          (tester) async {
        final api = _FakeCircleApi()
          ..errorOnNextTakeover = 'ERR_INTERNAL'
          ..status = 500;
        await _open(tester, _app(api, direction));

        await _takeOver(tester);

        expect(find.byKey(const Key('circleMutationError')), findsOneWidget);
        expect(find.byKey(const Key('takeOverCircle')), findsOneWidget);
      });

      testWidgets('an ended session signs the person out', (tester) async {
        final logouts = <String>[];
        final api = _FakeCircleApi()
          ..errorOnNextTakeover = 'ERR_UNAUTHORIZED'
          ..status = 401;
        await _open(tester, _app(api, direction, logouts: logouts));

        await _takeOver(tester);

        expect(logouts, ['logout']);
      });

      testWidgets('the button cannot send a second takeover while one runs',
          (tester) async {
        final api = _FakeCircleApi()..hold = Completer<void>();
        await _open(tester, _app(api, direction));

        await tester.tap(find.byKey(const Key('takeOverCircle')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('confirmTakeOverCircle')));
        // The spinner turns until the answer comes, so pump instead of settle.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        final button = tester
            .widget<ButtonStyleButton>(find.byKey(const Key('takeOverCircle')));
        expect(button.onPressed, isNull);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);

        api.hold!.complete();
        await tester.pumpAndSettle();
        expect(api.takeovers, ['circle-1']);
        expect(find.text(done), findsOneWidget);
      });

      testWidgets('cancelling changes nothing', (tester) async {
        final api = _FakeCircleApi();
        await _open(tester, _app(api, direction));
        await tester.tap(find.byKey(const Key('takeOverCircle')));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(TextButton).last);
        await tester.pumpAndSettle();
        expect(api.takeovers, isEmpty);
        expect(find.byKey(const Key('takeOverCircle')), findsOneWidget);
      });

      testWidgets('nothing is offered when the server says no', (tester) async {
        await _open(
            tester, _app(_FakeCircleApi(), direction, canTakeOver: false));
        expect(find.byKey(const Key('circleArchivedBanner')), findsOneWidget);
        expect(find.byKey(const Key('takeOverCircle')), findsNothing);
      });
    });
  }
}
