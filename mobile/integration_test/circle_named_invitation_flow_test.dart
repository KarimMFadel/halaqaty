import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_discovery_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_invitation_inbox_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_invitation_management_screen.dart';
import 'package:integration_test/integration_test.dart';

import '../test/helpers/halaqaty_test_app.dart';

const _circleId = 'circle-1';
const _teacherId = 'teacher-1';
const _studentId = 'student-1';
const _colleagueId = 'teacher-2';

/// A fake backend that keeps named invitations (T085, ADR-010) between the
/// staff screen and the recipient's inbox.
class _InvitationFlowApi extends CircleApiClient {
  _InvitationFlowApi() : super(Dio());

  final invitations = <CircleInvitation>[];
  final joinedCircleIds = <String>[];
  var _next = 0;

  List<CircleInvitation> _pending() => [
        for (final invitation in invitations)
          if (invitation.state == 'pending') invitation,
      ];

  @override
  Future<List<CircleUser>> searchUsers({
    required String firebaseIdToken,
    required String sessionId,
    required String query,
  }) async =>
      const [
        CircleUser(id: _studentId, displayName: 'أحمد'),
        CircleUser(id: _colleagueId, displayName: 'الأستاذة سلمى'),
      ];

  @override
  Future<CircleInvitation> createCircleInvitation({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
    required String recipientUserId,
    required CircleRole role,
  }) async {
    final invitation = CircleInvitation(
      id: 'invitation-${++_next}',
      circleId: circleId,
      inviterUserId: _teacherId,
      recipientUserId: recipientUserId,
      role: role,
      state: 'pending',
      createdAt: DateTime.utc(2026, 8, 1),
    );
    invitations.add(invitation);
    return invitation;
  }

  @override
  Future<List<CircleInvitation>> listCircleInvitations({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
  }) async =>
      _pending();

  @override
  Future<void> revokeCircleInvitation({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
    required String invitationId,
  }) async =>
      _setState(invitationId, 'revoked');

  @override
  Future<List<CircleInvitation>> listMyCircleInvitations({
    required String firebaseIdToken,
    required String sessionId,
  }) async =>
      [
        for (final invitation in _pending())
          if (invitation.recipientUserId == _studentId) invitation,
      ];

  @override
  Future<CircleInvitation> acceptCircleInvitation({
    required String firebaseIdToken,
    required String sessionId,
    required String invitationId,
  }) async {
    final accepted = _setState(invitationId, 'accepted');
    joinedCircleIds.add(accepted.circleId);
    return accepted;
  }

  @override
  Future<List<OwnershipTransfer>> listMyOwnershipTransfers({
    required String firebaseIdToken,
    required String sessionId,
  }) async =>
      const [];

  @override
  Future<List<CircleSummary>> listCircles({
    required String firebaseIdToken,
    required String sessionId,
  }) async =>
      [
        for (final id in joinedCircleIds)
          CircleSummary(
            id: id,
            name: 'حلقة النور',
            description: null,
            maxCapacity: 30,
            genderRestriction: 'unspecified',
            language: 'ar',
            createdAt: DateTime.utc(2026, 8, 1),
          ),
      ];

  CircleInvitation _setState(String invitationId, String state) {
    final index = invitations.indexWhere((item) => item.id == invitationId);
    final old = invitations[index];
    return invitations[index] = CircleInvitation(
      id: old.id,
      circleId: old.circleId,
      inviterUserId: old.inviterUserId,
      recipientUserId: old.recipientUserId,
      role: old.role,
      state: state,
      createdAt: old.createdAt,
    );
  }
}

Widget _app(_InvitationFlowApi api, Widget home) => ProviderScope(
      overrides: [
        circleApiClientProvider.overrideWithValue(api),
        circleCredentialsProvider.overrideWith(
          (_) => () => Future.value((token: 'token', sessionId: 'session')),
        ),
        circleDiscoveryControllerProvider.overrideWith(
          (_) => CircleDiscoveryController(
            apiClient: api,
            loadFirebaseIdToken: () async => 'token',
            readAuthState: () => const AuthState(sessionId: 'session'),
            logout: () async {},
          ),
        ),
      ],
      child: HalaqatyTestApp(
        home: Directionality(textDirection: TextDirection.rtl, child: home),
      ),
    );

Future<void> _invite(
    WidgetTester tester, String userId, CircleRole role) async {
  await tester.tap(find.byKey(const Key('circleInvitationRole')));
  await tester.pumpAndSettle();
  await tester
      .tap(find.text(role == CircleRole.teacher ? 'معلم' : 'طالب').last);
  await tester.pumpAndSettle();
  // Focus the field again: the role menu took the focus.
  await tester.tap(find.byKey(const Key('circleInvitationSearch')));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const Key('circleInvitationSearch')), 'أح');
  await tester.pumpAndSettle();
  // At large text the previous notice sits above the keyboard, over the
  // result row; clear it before sending.
  ScaffoldMessenger.of(tester.element(find.byType(Scaffold).first))
      .removeCurrentSnackBar();
  await tester.pumpAndSettle();
  await tester.tap(find.descendant(
    of: find.byKey(Key('circleInvitationUser-$userId')),
    matching: find.byIcon(Icons.send),
  ));
  await tester.pumpAndSettle();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
      'Named invitations: staff invite and revoke, the student accepts '
      'and sees the circle', (tester) async {
    final api = _InvitationFlowApi();
    await tester.pumpWidget(_app(
      api,
      const CircleInvitationManagementScreen(
        circleId: _circleId,
        canInviteTeacher: true,
        canRevokeInvitations: true,
      ),
    ));
    await tester.pumpAndSettle();

    await _invite(tester, _studentId, CircleRole.student);
    expect(find.text('أُرسلت دعوة الطالب'), findsOneWidget);
    await _invite(tester, _colleagueId, CircleRole.teacher);
    // The teacher notice waits behind the student one in the snack bar queue.
    expect(api.invitations.map((item) => (item.recipientUserId, item.role)), [
      (_studentId, CircleRole.student),
      (_colleagueId, CircleRole.teacher),
    ]);
    expect(find.byKey(const Key('pendingInvitation-invitation-1')),
        findsOneWidget);
    expect(find.byKey(const Key('pendingInvitation-invitation-2')),
        findsOneWidget);

    // The teacher invitation is withdrawn; the student one stays.
    // On a short phone the second invitation sits below the screen, and at
    // large text the teacher notice covers it.
    ScaffoldMessenger.of(tester.element(find.byType(Scaffold).first))
        .removeCurrentSnackBar();
    await tester
        .ensureVisible(find.byKey(const Key('revokeInvitation-invitation-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('revokeInvitation-invitation-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إلغاء الدعوة').last);
    await tester.pumpAndSettle();
    expect(
        find.byKey(const Key('pendingInvitation-invitation-2')), findsNothing);
    expect(api.invitations.last.state, 'revoked');

    // The student opens their inbox and accepts.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_app(api, const CircleInvitationInboxScreen()));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const Key('inboxInvitation-invitation-1')), findsOneWidget);
    await tester.tap(find.byKey(const Key('acceptInvitation-invitation-1')));
    await tester.pumpAndSettle();

    expect(find.text('تم قبول الدعوة'), findsOneWidget);
    expect(api.joinedCircleIds, [_circleId]);
    expect(find.byKey(const Key('inboxInvitation-invitation-1')), findsNothing);
  });
}
