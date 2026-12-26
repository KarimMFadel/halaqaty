import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_detail_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_join_requests_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_management_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_members_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_retirement_screen.dart';

import '../../helpers/stub_auth_notifier.dart';

const _circleId = 'circle-1';
const _teacherId = 'member-0';

/// Circle data that changes between two openings of a page.
class _Server extends CircleApiClient {
  _Server() : super(Dio());

  String name = 'Old name';
  int memberCount = 1;

  /// When set, requests wait for it, so a test can look at the page meanwhile.
  Completer<void>? gate;

  /// Status of the next answers; 0 stands for no connection.
  int? failure;
  int circleRequests = 0;
  int memberRequests = 0;

  Future<void> _answer() async {
    final failure = this.failure;
    await gate?.future;
    if (failure == null) return;
    final request = RequestOptions();
    throw DioException(
      requestOptions: request,
      response: failure == 0
          ? null
          : Response<void>(requestOptions: request, statusCode: failure),
    );
  }

  @override
  Future<CircleResponse> getCircle({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
  }) async {
    circleRequests++;
    await _answer();
    return CircleResponse(
      id: circleId,
      name: name,
      inviteCode: 'invite-code',
      inviteLink: 'https://example.invalid/invite-code',
      createdAt: DateTime.utc(2026),
    );
  }

  @override
  Future<List<JoinRequest>> listJoinRequests({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
  }) async =>
      const [];

  @override
  Future<List<CircleMember>> listCircleMembers({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
  }) async {
    memberRequests++;
    await _answer();
    return [
      for (var i = 0; i < memberCount; i++)
        CircleMember(
          userId: 'member-$i',
          displayName: 'Person $i',
          role: i == 0 ? CircleRole.teacher : CircleRole.student,
          joinedAt: DateTime.utc(2026),
        ),
    ];
  }
}

void main() {
  late _Server server;
  late StubAuthNotifier auth;

  setUp(() => server = _Server());

  /// An app whose only button opens [page], so a test can open it again.
  Future<void> pumpApp(WidgetTester tester, Widget page) {
    auth = StubAuthNotifier()..becomeAuthenticated('session-of-a');
    return tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          authControllerProvider.overrideWith((_) => auth),
          circleApiClientProvider.overrideWithValue(server),
          circleCredentialsProvider.overrideWith((ref) {
            final session = ref
                .watch(authControllerProvider.select((auth) => auth.sessionId));
            return () async => (token: 'token', sessionId: session!);
          }),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute<void>(builder: (_) => page)),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> goBack(WidgetTester tester) async {
    Navigator.of(tester.element(find.byType(Scaffold).last)).pop();
    await tester.pumpAndSettle();
  }

  const membersPage =
      CircleMembersScreen(circleId: _circleId, currentUserId: _teacherId);
  const detailPage =
      CircleDetailScreen(circleId: _circleId, currentUserId: _teacherId);

  testWidgets('the first opening loads once', (tester) async {
    await pumpApp(tester, membersPage);
    await open(tester);

    expect(server.circleRequests, 1);
    expect(server.memberRequests, 1);
  });

  testWidgets('members who joined meanwhile show when the page opens again',
      (tester) async {
    await pumpApp(tester, membersPage);
    await open(tester);
    await goBack(tester);

    server
      ..memberCount = 3
      ..gate = Completer<void>();
    await open(tester);

    // The old list stays on screen until the new one arrives.
    expect(find.byType(HalaqatyLoading), findsNothing);
    expect(find.text('Person 0'), findsOneWidget);
    expect(find.text('Person 2'), findsNothing);

    server.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Person 2'), findsOneWidget);
  });

  testWidgets('a reload keeps the place the reader scrolled to',
      (tester) async {
    server.memberCount = 40;
    await pumpApp(tester, membersPage);
    await open(tester);
    await goBack(tester);
    server
      ..memberCount = 41
      ..gate = Completer<void>();
    await open(tester);
    await tester.drag(
        find.byKey(const Key('circleMembersList')), const Offset(0, -900));
    await tester.pumpAndSettle();
    double offset() => tester
        .state<ScrollableState>(find.descendant(
            of: find.byKey(const Key('circleMembersList')),
            matching: find.byType(Scrollable)))
        .position
        .pixels;
    final before = offset();

    server.gate!.complete();
    await tester.pumpAndSettle();

    expect(before, greaterThan(0));
    expect(offset(), before);
  });

  testWidgets('the circle page shows the new details when it opens again',
      (tester) async {
    await pumpApp(tester, detailPage);
    await open(tester);
    expect(find.text('Old name'), findsOneWidget);
    await goBack(tester);

    server.name = 'New name';
    await open(tester);

    expect(find.text('New name'), findsOneWidget);
    expect(find.text('Old name'), findsNothing);
  });

  testWidgets('management and archive pages also load again', (tester) async {
    for (final page in const [
      CircleManagementScreen(circleId: _circleId, currentUserId: _teacherId),
      CircleRetirementScreen(circleId: _circleId, currentUserId: _teacherId),
    ]) {
      await pumpApp(tester, page);
      await open(tester);
      await goBack(tester);
      final before = (server.circleRequests, server.memberRequests);
      await open(tester);
      expect((
        server.circleRequests,
        server.memberRequests
      ), (
        before.$1 + 1,
        before.$2 + 1
      ), reason: '${page.runtimeType}');
      await goBack(tester);
    }
  });

  testWidgets('the join requests page shows the setting of this moment',
      (tester) async {
    await pumpApp(tester, const CircleJoinRequestsScreen(circleId: _circleId));
    await open(tester);
    await goBack(tester);
    await open(tester);

    expect(server.circleRequests, 2);
    expect(find.byKey(const Key('joinApprovalSwitch')), findsOneWidget);
    await goBack(tester);

    server.failure = 403;
    await open(tester);
    expect(find.byKey(const Key('joinApprovalSwitch')), findsNothing);
  });

  testWidgets('a failed reload keeps the old data on every circle page',
      (tester) async {
    for (final (page, old) in [
      (detailPage, find.text('Old name')),
      (membersPage, find.text('Person 0')),
      (
        const CircleManagementScreen(
            circleId: _circleId, currentUserId: _teacherId),
        find.text('Person 0')
      ),
      (
        const CircleRetirementScreen(
            circleId: _circleId, currentUserId: _teacherId),
        find.byKey(const Key('archiveCircleButton'))
      ),
    ]) {
      server.failure = null;
      await pumpApp(tester, page);
      await open(tester);
      await goBack(tester);

      server.failure = 0;
      await open(tester);

      expect(old, findsOneWidget, reason: '${page.runtimeType}');
      await goBack(tester);
    }
  });

  testWidgets('a circle closed to the reader does not stay on screen',
      (tester) async {
    for (final (page, old) in [
      (detailPage, 'Old name'),
      (membersPage, 'Person 0'),
    ]) {
      for (final status in [403, 404]) {
        server.failure = null;
        await pumpApp(tester, page);
        await open(tester);
        expect(find.text(old), findsOneWidget);
        await goBack(tester);

        server.failure = status;
        await open(tester);

        expect(find.text(old), findsNothing,
            reason: '${page.runtimeType} after $status');

        // Nor does it come back when the next load finds no connection.
        server.failure = 0;
        if (page == membersPage) {
          await tester.tap(find.byKey(const Key('circleMembersRetry')));
          await tester.pumpAndSettle();
          expect(find.text(old), findsNothing, reason: 'retry after $status');
        }
        await goBack(tester);
        await open(tester);
        expect(find.text(old), findsNothing,
            reason: '${page.runtimeType} offline after $status');

        server.failure = null;
        await goBack(tester);
        await open(tester);
        expect(find.text(old), findsOneWidget, reason: 'let in again');
        await goBack(tester);
      }
    }
  });

  testWidgets('the next account never sees the circle of the one before',
      (tester) async {
    await pumpApp(tester, detailPage);
    await open(tester);
    expect(find.text('Old name'), findsOneWidget);
    await goBack(tester);

    auth
      ..becomeUnauthenticated()
      ..becomeAuthenticated('session-of-b');
    await tester.pumpAndSettle();
    server.failure = 0;
    await open(tester);

    expect(find.text('Old name'), findsNothing);
    expect(find.byKey(const Key('circleDetailRetry')), findsOneWidget);
  });
}
