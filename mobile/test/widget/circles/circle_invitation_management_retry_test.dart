import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_invitation_management_screen.dart';

class _RevokeApi extends CircleApiClient {
  _RevokeApi() : super(Dio());
  int calls = 0;
  Completer<void> pending = Completer<void>();

  @override
  Future<void> revokeCircleInvitation({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
    required String invitationId,
  }) {
    calls++;
    return pending.future;
  }
}

void main() {
  testWidgets('pending revoke cannot be repeated and failure allows retry',
      (tester) async {
    final api = _RevokeApi();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        circleApiClientProvider.overrideWithValue(api),
        circleCredentialsProvider.overrideWith(
            (ref) => () async => (token: 'token', sessionId: 'session')),
        circleInvitationsProvider.overrideWith((ref, circleId) async => [
              CircleInvitation(
                id: 'invite',
                circleId: circleId,
                inviterUserId: 'manager',
                recipientUserId: 'student',
                role: CircleRole.student,
                state: 'pending',
                createdAt: DateTime.utc(2026),
              ),
            ]),
      ],
      child: const MaterialApp(
          home: CircleInvitationManagementScreen(
        circleId: 'circle',
        canInviteTeacher: true,
        canRevokeInvitations: true,
      )),
    ));
    await tester.pumpAndSettle();
    final revoke = find.byKey(const Key('revokeInvitation-invite'));
    await tester.ensureVisible(revoke);
    final open = tester.widget<IconButton>(revoke).onPressed!;
    open();
    open();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(AlertDialog), findsOneWidget);
    final confirm = tester
        .widget<FilledButton>(find.widgetWithText(FilledButton, 'Revoke'))
        .onPressed!;
    confirm();
    confirm();
    await tester.pump();
    expect(api.calls, 1);
    expect(tester.widget<IconButton>(revoke).onPressed, isNull);
    api.pending.completeError(DioException(
      requestOptions: RequestOptions(path: '/revoke'),
      type: DioExceptionType.connectionError,
    ));
    await tester.pumpAndSettle();
    expect(find.text('Could not complete the action'), findsOneWidget);
    api.pending = Completer<void>();
    await tester.tap(revoke);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Revoke'));
    await tester.pump();
    expect(api.calls, 2);
    await tester.pumpWidget(const SizedBox.shrink());
    api.pending.complete();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('cancelling a second dialog does not release an active revoke',
      (tester) async {
    final api = _RevokeApi();
    const screen = CircleInvitationManagementScreen(
      circleId: 'circle',
      canInviteTeacher: true,
      canRevokeInvitations: true,
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [
        circleApiClientProvider.overrideWithValue(api),
        circleCredentialsProvider.overrideWith(
            (ref) => () async => (token: 'token', sessionId: 'session')),
        circleInvitationsProvider.overrideWith((ref, circleId) async => [
              CircleInvitation(
                id: 'invite',
                circleId: circleId,
                inviterUserId: 'manager',
                recipientUserId: 'student',
                role: CircleRole.student,
                state: 'pending',
                createdAt: DateTime.utc(2026),
              ),
            ]),
      ],
      child: const MaterialApp(
          home: Row(children: [
        Expanded(child: screen),
        Expanded(child: screen),
      ])),
    ));
    await tester.pumpAndSettle();
    final buttons = find.byKey(const Key('revokeInvitation-invite'));
    tester.widget<IconButton>(buttons.first).onPressed!();
    tester.widget<IconButton>(buttons.last).onPressed!();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Revoke').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(api.calls, 1);
    await tester.tap(find.text('Keep').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widget<IconButton>(buttons.first).onPressed, isNull);
    expect(tester.widget<IconButton>(buttons.last).onPressed, isNull);
    api.pending.complete();
    await tester.pumpAndSettle();
  });

  for (final rtl in [true, false]) {
    testWidgets(
        'manager retries failed invitations load (${rtl ? 'RTL' : 'LTR'})',
        (tester) async {
      var attempts = 0;
      await tester.pumpWidget(ProviderScope(
        overrides: [
          circleInvitationsProvider.overrideWith((ref, circleId) async {
            if (++attempts == 1) throw Exception('offline');
            return [
              CircleInvitation(
                  id: 'recovered',
                  circleId: circleId,
                  inviterUserId: 'manager',
                  recipientUserId: 'student',
                  role: CircleRole.student,
                  state: 'pending',
                  createdAt: DateTime.utc(2026, 11, 22))
            ];
          }),
        ],
        child: MaterialApp(
            home: Directionality(
          textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
          child: const CircleInvitationManagementScreen(
              circleId: 'circle-1',
              canInviteTeacher: true,
              canRevokeInvitations: true),
        )),
      ));
      await tester.pumpAndSettle();
      expect(
          find.text(rtl ? 'تعذر تحميل الدعوات' : 'Could not load invitations'),
          findsOneWidget);
      await tester.tap(find.text(rtl ? 'إعادة المحاولة' : 'Retry'));
      await tester.pumpAndSettle();
      expect(
          find.byKey(const Key('pendingInvitation-recovered')), findsOneWidget);
    });
  }
}
