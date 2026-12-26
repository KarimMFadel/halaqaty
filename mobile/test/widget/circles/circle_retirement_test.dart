import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_retirement_screen.dart';

import '../../helpers/arabic_text.dart';

class _ArchiveApiClient extends CircleApiClient {
  _ArchiveApiClient({this.conflictCode}) : super(Dio());

  final String? conflictCode;

  @override
  Future<void> archiveCircle({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
  }) async =>
      throw DioException(
        requestOptions: RequestOptions(path: '/circles/$circleId'),
        response: conflictCode == null
            ? null
            : Response(
                requestOptions: RequestOptions(path: '/circles/$circleId'),
                statusCode: 409,
                data: {
                  'error': {'code': conflictCode, 'message': 'conflict'},
                },
              ),
      );
}

Widget _build({
  CircleRole role = CircleRole.teacher,
  bool isArchived = false,
  CircleApiClient? apiClient,
  bool missingCredentials = false,
  TextDirection textDirection = TextDirection.rtl,
}) =>
    ProviderScope(
      overrides: [
        circleCredentialsProvider.overrideWith(
          (_) => () => missingCredentials
              ? Future.error(StateError('missing credentials'))
              : Future.value((token: 'token', sessionId: 'session')),
        ),
        if (apiClient != null)
          circleApiClientProvider.overrideWithValue(apiClient),
        circleDetailProvider('circle-1').overrideWith(
          (_) => Future.value(CircleResponse(
            id: 'circle-1',
            name: 'حلقة النور',
            inviteCode: 'HLQ-7X2K',
            inviteLink: 'https://halaqaty.app/join/HLQ-7X2K',
            createdAt: DateTime.utc(2026, 8, 1),
            isArchived: isArchived,
          )),
        ),
        circleMembersProvider('circle-1').overrideWith(
          (_) => Future.value([
            CircleMember(
              userId: 'current-user',
              displayName: 'مريم',
              role: role,
              joinedAt: DateTime.utc(2026, 8, 1),
            ),
          ]),
        ),
      ],
      child: MaterialApp(
        builder: (_, child) =>
            Directionality(textDirection: textDirection, child: child!),
        home: const CircleRetirementScreen(
          circleId: 'circle-1',
          currentUserId: 'current-user',
        ),
      ),
    );

void main() {
  testWidgets('CircleRetirementScreen confirms archive before retirement',
      (tester) async {
    await tester.pumpWidget(_build());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('archiveCircleButton')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('confirmCircleArchive')), findsOneWidget);
  });

  testWidgets('CircleRetirementScreen localizes its title in English',
      (tester) async {
    await tester.pumpWidget(_build(textDirection: TextDirection.ltr));
    await tester.pumpAndSettle();

    expect(find.text('Archive circle'), findsOneWidget);
    expectNoArabic(tester);
    await tester.tap(find.byKey(const Key('archiveCircleButton')));
    await tester.pumpAndSettle();
    expectNoArabic(tester);
  });

  testWidgets('CircleRetirementScreen explains in English why it is closed',
      (tester) async {
    for (final screen in [
      _build(textDirection: TextDirection.ltr, isArchived: true),
      _build(textDirection: TextDirection.ltr, role: CircleRole.supervisor),
    ]) {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(screen);
      await tester.pumpAndSettle();
      expectNoArabic(tester);
    }
  });

  testWidgets('CircleRetirementScreen hides archive for archived circles',
      (tester) async {
    await tester.pumpWidget(_build(isArchived: true));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('archiveCircleButton')), findsNothing);
  });

  testWidgets('CircleRetirementScreen hides archive for non-teachers',
      (tester) async {
    await tester.pumpWidget(_build(role: CircleRole.supervisor));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('archiveCircleButton')), findsNothing);
  });

  testWidgets('CircleRetirementScreen renders a safe archive failure',
      (tester) async {
    await tester.pumpWidget(_build(apiClient: _ArchiveApiClient()));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('archiveCircleButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirmCircleArchive')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('circleMutationError')), findsOneWidget);
    expect(find.textContaining('تعذر'), findsWidgets);
  });

  for (final (direction, message) in [
    (
      TextDirection.rtl,
      'توجد جلسة نشطة في الحلقة. أنهِ الجلسة أولاً ثم أرشف الحلقة.',
    ),
    (
      TextDirection.ltr,
      'This circle has an active session. End the session first, then archive the circle.',
    ),
  ]) {
    testWidgets(
        'CircleRetirementScreen asks to end the session first (${direction.name})',
        (tester) async {
      await tester.pumpWidget(_build(
        apiClient: _ArchiveApiClient(conflictCode: 'ERR_CIRCLE_SESSION_ACTIVE'),
        textDirection: direction,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('archiveCircleButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirmCircleArchive')));
      await tester.pumpAndSettle();

      expect(find.text(message), findsOneWidget);
      expect(find.byKey(const Key('circleMutationError')), findsNothing);
      expect(find.byKey(const Key('confirmCircleArchive')), findsNothing);
      expect(find.byKey(const Key('archiveCircleButton')), findsOneWidget);
    });
  }

  testWidgets('CircleRetirementScreen keeps other conflicts generic',
      (tester) async {
    await tester.pumpWidget(
        _build(apiClient: _ArchiveApiClient(conflictCode: 'ERR_CONFLICT')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('archiveCircleButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirmCircleArchive')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('circleMutationError')), findsOneWidget);
    expect(find.byKey(const Key('circleArchiveSessionActive')), findsNothing);
  });

  testWidgets('CircleRetirementScreen renders missing credentials safely',
      (tester) async {
    await tester.pumpWidget(_build(missingCredentials: true));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('archiveCircleButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirmCircleArchive')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('circleMutationError')), findsOneWidget);
  });
}
