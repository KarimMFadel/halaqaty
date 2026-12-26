import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'dart:async';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_discovery_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_invitation_inbox_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_invitation_management_screen.dart';

class _InvitationApi extends CircleApiClient {
  _InvitationApi() : super(Dio());

  String? invitedUserId;
  CircleRole? invitedRole;
  String? acceptedInvitationId;
  int acceptCalls = 0;
  Completer<void>? acceptBarrier;
  bool failAccept = false;
  Completer<void>? inviteBarrier;
  int inviteCalls = 0;
  Completer<void>? listCirclesBarrier;

  @override
  Future<List<CircleUser>> searchUsers({
    required String firebaseIdToken,
    required String sessionId,
    required String query,
  }) async =>
      [const CircleUser(id: 'user-1', displayName: 'Amina')];

  @override
  Future<CircleInvitation> createCircleInvitation({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
    required String recipientUserId,
    required CircleRole role,
  }) async {
    inviteCalls++;
    await inviteBarrier?.future;
    invitedUserId = recipientUserId;
    invitedRole = role;
    return CircleInvitation(
      id: 'invitation-1',
      circleId: circleId,
      inviterUserId: 'manager-1',
      recipientUserId: recipientUserId,
      role: role,
      state: 'pending',
      createdAt: DateTime.utc(2026, 11, 22),
    );
  }

  @override
  Future<List<CircleInvitation>> listCircleInvitations({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
  }) async =>
      const [];

  @override
  Future<CircleInvitation> acceptCircleInvitation({
    required String firebaseIdToken,
    required String sessionId,
    required String invitationId,
  }) async {
    acceptCalls++;
    await acceptBarrier?.future;
    if (failAccept) {
      throw DioException(requestOptions: RequestOptions(path: '/accept'));
    }
    acceptedInvitationId = invitationId;
    return CircleInvitation(
      id: invitationId,
      circleId: 'circle-1',
      inviterUserId: 'manager-1',
      recipientUserId: 'recipient-1',
      role: CircleRole.teacher,
      state: 'accepted',
      createdAt: DateTime.utc(2026, 11, 22),
    );
  }

  @override
  Future<List<CircleSummary>> listCircles({
    required String firebaseIdToken,
    required String sessionId,
  }) async {
    await listCirclesBarrier?.future;
    return const [];
  }
}

void main() {
  testWidgets('manager can send a named teacher invitation', (tester) async {
    final api = _InvitationApi();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          circleCredentialsProvider.overrideWith(
            (_) => () => Future.value((token: 'token', sessionId: 'session')),
          ),
          circleApiClientProvider.overrideWithValue(api),
        ],
        child: const MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: CircleInvitationManagementScreen(
              circleId: 'circle-1',
              canInviteTeacher: true,
              canRevokeInvitations: true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
        find.byKey(const Key('circleInvitationSearch')), 'Am');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('circleInvitationRole')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('معلم').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('إرسال الدعوة'));
    await tester.pumpAndSettle();

    expect(api.invitedUserId, 'user-1');
    expect(api.invitedRole, CircleRole.teacher);
    expect(find.text('أُرسلت دعوة المعلم؛ يلزم قبولها'), findsOneWidget);
  });

  testWidgets('manager cannot replace an invitation while send is pending',
      (tester) async {
    final api = _InvitationApi()..inviteBarrier = Completer<void>();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        circleCredentialsProvider.overrideWith(
          (_) => () => Future.value((token: 'token', sessionId: 'session')),
        ),
        circleApiClientProvider.overrideWithValue(api),
      ],
      child: const MaterialApp(
        home: CircleInvitationManagementScreen(
          circleId: 'circle-1',
          canInviteTeacher: true,
          canRevokeInvitations: true,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const Key('circleInvitationSearch')), 'Am');
    await tester.pumpAndSettle();

    final send = find.byTooltip('Send invitation');
    await tester.tap(send);
    await tester.pump();
    await tester.tap(send, warnIfMissed: false);
    await tester.pump();

    expect(api.inviteCalls, 1);
    final sendButton = find.descendant(
      of: find.byKey(const Key('circleInvitationUser-user-1')),
      matching: find.byType(IconButton),
    );
    expect(tester.widget<IconButton>(sendButton).onPressed, isNull);
    await tester.enterText(
        find.byKey(const Key('circleInvitationSearch')), 'New search');
    await tester.pump();
    await tester.pump();
    api.inviteBarrier!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Student invitation sent'), findsOneWidget);
    expect(find.text('New search'), findsOneWidget);
  });

  for (final rtl in [true, false]) {
    testWidgets('inbox retries a failed load (${rtl ? 'RTL' : 'LTR'})',
        (tester) async {
      var attempts = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            myCircleInvitationsProvider.overrideWith((_) async {
              if (++attempts == 1) throw Exception('offline');
              return [
                CircleInvitation(
                  id: 'retry-invitation',
                  circleId: 'circle-1',
                  inviterUserId: 'manager-1',
                  recipientUserId: 'recipient-1',
                  role: CircleRole.teacher,
                  state: 'pending',
                  createdAt: DateTime.utc(2026, 11, 22),
                ),
              ];
            }),
          ],
          child: MaterialApp(
            home: Directionality(
              textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
              child: const CircleInvitationInboxScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
          find.text(rtl ? 'تعذر تحميل الدعوات' : 'Could not load invitations'),
          findsOneWidget);
      final errorText =
          find.text(rtl ? 'تعذر تحميل الدعوات' : 'Could not load invitations');
      final liveRegion = find.ancestor(
        of: errorText,
        matching: find.byWidgetPredicate((widget) =>
            widget is Semantics && widget.properties.liveRegion == true),
      );
      expect(liveRegion, findsOneWidget);
      final retry = find.text(rtl ? 'إعادة المحاولة' : 'Retry');
      expect(retry, findsOneWidget);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('inboxInvitation-retry-invitation')),
          findsOneWidget);
    });
  }

  testWidgets('recipient accepts a named teacher invitation', (tester) async {
    final api = _InvitationApi();
    final invitation = CircleInvitation(
      id: 'invitation-1',
      circleId: 'circle-1',
      inviterUserId: 'manager-1',
      recipientUserId: 'recipient-1',
      role: CircleRole.teacher,
      state: 'pending',
      createdAt: DateTime.utc(2026, 11, 22),
    );
    final discoveryController = CircleDiscoveryController(
      apiClient: api,
      loadFirebaseIdToken: () async => 'token',
      readAuthState: () => const AuthState(sessionId: 'session'),
      logout: () async {},
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          circleCredentialsProvider.overrideWith(
            (_) => () => Future.value((token: 'token', sessionId: 'session')),
          ),
          circleApiClientProvider.overrideWithValue(api),
          myCircleInvitationsProvider.overrideWith(
            (_) => Future.value([invitation]),
          ),
          circleDiscoveryControllerProvider.overrideWith(
            (_) => discoveryController,
          ),
        ],
        child: const MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: CircleInvitationInboxScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('دعوة لتولي دور المعلم'), findsOneWidget);
    await tester.tap(find.byKey(const Key('acceptInvitation-invitation-1')));
    await tester.pumpAndSettle();

    expect(api.acceptedInvitationId, 'invitation-1');
    expect(find.text('تم قبول الدعوة'), findsOneWidget);
  });

  testWidgets('inbox prevents duplicate acceptance while request is pending',
      (tester) async {
    final api = _InvitationApi()..acceptBarrier = Completer<void>();
    final invitation = CircleInvitation(
      id: 'invitation-1',
      circleId: 'circle-1',
      inviterUserId: 'manager-1',
      recipientUserId: 'recipient-1',
      role: CircleRole.teacher,
      state: 'pending',
      createdAt: DateTime.utc(2026, 11, 22),
    );
    final discoveryController = CircleDiscoveryController(
      apiClient: api,
      loadFirebaseIdToken: () async => 'token',
      readAuthState: () => const AuthState(sessionId: 'session'),
      logout: () async {},
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [
        circleCredentialsProvider.overrideWith(
          (_) => () => Future.value((token: 'token', sessionId: 'session')),
        ),
        circleApiClientProvider.overrideWithValue(api),
        myCircleInvitationsProvider.overrideWith((_) async => [invitation]),
        circleDiscoveryControllerProvider.overrideWith(
          (_) => discoveryController,
        ),
      ],
      child: const MaterialApp(home: CircleInvitationInboxScreen()),
    ));
    await tester.pumpAndSettle();

    final accept = find.byKey(const Key('acceptInvitation-invitation-1'));
    await tester.tap(accept);
    await tester.pump();
    await tester.tap(accept, warnIfMissed: false);
    await tester.pump();

    expect(api.acceptCalls, 1);
    expect(tester.widget<FilledButton>(accept).onPressed, isNull);
    expect(find.bySemanticsLabel('Accepting invitation'), findsOneWidget);
    api.acceptBarrier!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Invitation accepted'), findsOneWidget);
  });

  testWidgets('failed acceptance re-enables the action', (tester) async {
    final api = _InvitationApi()
      ..acceptBarrier = Completer<void>()
      ..failAccept = true;
    final invitation = CircleInvitation(
      id: 'invitation-1',
      circleId: 'circle-1',
      inviterUserId: 'manager-1',
      recipientUserId: 'recipient-1',
      role: CircleRole.teacher,
      state: 'pending',
      createdAt: DateTime.utc(2026, 11, 22),
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [
        circleCredentialsProvider.overrideWith(
          (_) => () => Future.value((token: 'token', sessionId: 'session')),
        ),
        circleApiClientProvider.overrideWithValue(api),
        myCircleInvitationsProvider.overrideWith((_) async => [invitation]),
      ],
      child: const MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: CircleInvitationInboxScreen(),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final accept = find.byKey(const Key('acceptInvitation-invitation-1'));
    await tester.tap(accept);
    await tester.pump();
    expect(find.bySemanticsLabel('جارٍ قبول الدعوة'), findsOneWidget);
    api.acceptBarrier!.complete();
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(accept).onPressed, isNotNull);
    expect(find.text('تعذر قبول الدعوة'), findsOneWidget);
  });

  testWidgets('acceptance confirmation survives removal of the invitation row',
      (tester) async {
    final api = _InvitationApi()..listCirclesBarrier = Completer<void>();
    final invitation = CircleInvitation(
      id: 'invitation-1',
      circleId: 'circle-1',
      inviterUserId: 'manager-1',
      recipientUserId: 'recipient-1',
      role: CircleRole.teacher,
      state: 'pending',
      createdAt: DateTime.utc(2026, 11, 22),
    );
    final discoveryController = CircleDiscoveryController(
      apiClient: api,
      loadFirebaseIdToken: () async => 'token',
      readAuthState: () => const AuthState(sessionId: 'session'),
      logout: () async {},
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [
        circleCredentialsProvider.overrideWith(
          (_) => () => Future.value((token: 'token', sessionId: 'session')),
        ),
        circleApiClientProvider.overrideWithValue(api),
        myCircleInvitationsProvider.overrideWith(
            (_) async => api.acceptedInvitationId == null ? [invitation] : []),
        circleDiscoveryControllerProvider.overrideWith(
          (_) => discoveryController,
        ),
      ],
      child: const MaterialApp(home: CircleInvitationInboxScreen()),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('acceptInvitation-invitation-1')));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('inboxInvitation-invitation-1')), findsNothing);
    api.listCirclesBarrier!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Invitation accepted'), findsOneWidget);
  });

  testWidgets('accept stays disabled when the invitation list rebuilds',
      (tester) async {
    final api = _InvitationApi()..acceptBarrier = Completer<void>();
    final invitation = CircleInvitation(
      id: 'invitation-1',
      circleId: 'circle-1',
      inviterUserId: 'manager-1',
      recipientUserId: 'recipient-1',
      role: CircleRole.teacher,
      state: 'pending',
      createdAt: DateTime.utc(2026, 11, 22),
    );
    final controller = CircleDiscoveryController(
      apiClient: api,
      loadFirebaseIdToken: () async => 'token',
      readAuthState: () => const AuthState(sessionId: 'session'),
      logout: () async {},
    );
    var listCalls = 0;
    final container = ProviderContainer(overrides: [
      circleCredentialsProvider.overrideWith(
        (_) => () => Future.value((token: 'token', sessionId: 'session')),
      ),
      circleApiClientProvider.overrideWithValue(api),
      myCircleInvitationsProvider.overrideWith((_) async {
        listCalls++;
        return listCalls == 2 ? [] : [invitation];
      }),
      circleDiscoveryControllerProvider.overrideWith((_) => controller),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: CircleInvitationInboxScreen()),
    ));
    await tester.pumpAndSettle();
    final button = find.byKey(const Key('acceptInvitation-invitation-1'));
    await tester.tap(button);
    await tester.pump();
    container.invalidate(myCircleInvitationsProvider);
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('inboxInvitation-invitation-1')), findsNothing);
    container.invalidate(myCircleInvitationsProvider);
    await tester.pump();
    await tester.pump();
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    expect(api.acceptCalls, 1);
    api.acceptBarrier!.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('leaving the inbox during a failed acceptance is safe',
      (tester) async {
    final api = _InvitationApi()
      ..acceptBarrier = Completer<void>()
      ..failAccept = true;
    final invitation = CircleInvitation(
      id: 'invitation-1',
      circleId: 'circle-1',
      inviterUserId: 'manager-1',
      recipientUserId: 'recipient-1',
      role: CircleRole.teacher,
      state: 'pending',
      createdAt: DateTime.utc(2026, 11, 22),
    );
    final container = ProviderContainer(overrides: [
      circleCredentialsProvider.overrideWith(
        (_) => () => Future.value((token: 'token', sessionId: 'session')),
      ),
      circleApiClientProvider.overrideWithValue(api),
      myCircleInvitationsProvider.overrideWith((_) async => [invitation]),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: CircleInvitationInboxScreen()),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('acceptInvitation-invitation-1')));
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    api.acceptBarrier!.complete();
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(api.acceptCalls, 1);
  });
}
