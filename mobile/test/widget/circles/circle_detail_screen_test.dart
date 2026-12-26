import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/circle_excuses_screen.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_detail_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_management_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_members_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_retirement_screen.dart';
import 'package:halaqaty_mobile/features/progress/presentation/circle_progress_screen.dart';
import 'package:halaqaty_mobile/features/sessions/application/circle_sessions_controller.dart';
import 'package:halaqaty_mobile/features/sessions/data/session_api_client.dart';

import '../../helpers/fake_excuse_server.dart' show signedInAs;
import '../../helpers/halaqaty_test_app.dart';
import '../../helpers/small_phone.dart';
import '../../helpers/stub_auth_notifier.dart';

void main() {
  testWidgets('CircleDetailScreen: uses ambient LTR labels', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((_) => StubAuthNotifier()),
          circleDetailProvider('circle-1').overrideWith(
            (_) => Future.value(_circle()),
          ),
        ],
        child: const MaterialApp(
          home: CircleDetailScreen(circleId: 'circle-1'),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Circle details'), findsOneWidget);
    expect(find.byKey(const Key('circleIdentityHeader')), findsOneWidget);
    expect(find.text('Maximum capacity'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Members'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Members'), findsOneWidget);
    final membersTile = tester.widget<ListTile>(
      find
          .ancestor(
            of: find.text('Members'),
            matching: find.byType(ListTile),
          )
          .first,
    );
    expect((membersTile.trailing! as Icon).icon, Icons.chevron_right);
  });

  testWidgets('CircleDetailScreen: prioritizes sessions and groups shortcuts',
      (tester) async {
    tester.view.physicalSize = const Size(900, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          circleDetailProvider('circle-1').overrideWith(
            (_) => Future.value(_circle()),
          ),
          circleMembersProvider('circle-1').overrideWith(
            (_) => Future.value([
              CircleMember(
                userId: 'teacher-1',
                displayName: 'Teacher',
                role: CircleRole.teacher,
                joinedAt: DateTime.utc(2026, 8, 1),
              ),
            ]),
          ),
        ],
        child: const MaterialApp(
          home: CircleDetailScreen(
            circleId: 'circle-1',
            currentUserId: 'teacher-1',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final sessionsTop = tester
        .getTopLeft(
          find.byKey(const Key('circleSessionsSection')),
        )
        .dy;
    final metadataTop = tester.getTopLeft(find.text('Maximum capacity')).dy;
    final membersTop = tester.getTopLeft(find.text('Members')).dy;
    final chatTop =
        tester.getTopLeft(find.byKey(const Key('openCircleChat'))).dy;
    final scheduleTop =
        tester.getTopLeft(find.byKey(const Key('openCircleSchedule'))).dy;
    final managementTop =
        tester.getTopLeft(find.byKey(const Key('openCircleManagement'))).dy;
    final retirementTop =
        tester.getTopLeft(find.byKey(const Key('openCircleRetirement'))).dy;

    expect(sessionsTop, lessThan(metadataTop));
    expect(membersTop, lessThan(chatTop));
    expect(chatTop, lessThan(scheduleTop));
    expect(scheduleTop, lessThan(managementTop));
    expect(managementTop, lessThan(retirementTop));
  });

  testWidgets('CircleDetailScreen: constrains long circle names',
      (tester) async {
    const longName = 'T064-direct-denied-teacher-teacher-178948869274982';
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((_) => StubAuthNotifier()),
          circleDetailProvider('circle-1').overrideWith(
            (_) => Future.value(_circle(name: longName)),
          ),
        ],
        child: const MaterialApp(
          home: CircleDetailScreen(circleId: 'circle-1'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final title = tester.widget<Text>(find.text(longName));
    expect(title.maxLines, 2);
    expect(title.overflow, TextOverflow.ellipsis);
  });

  testWidgets('CircleDetailScreen: mirrors archived banner in RTL',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((_) => StubAuthNotifier()),
          circleDetailProvider('circle-1').overrideWith(
            (_) => Future.value(_circle(isArchived: true)),
          ),
        ],
        child: const MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: CircleDetailScreen(circleId: 'circle-1'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('تفاصيل الحلقة'), findsOneWidget);
    final banner = tester.widget<Container>(
      find.byKey(const Key('circleArchivedBanner')),
    );
    final scheme =
        Theme.of(tester.element(find.byType(CircleDetailScreen))).colorScheme;
    expect(banner.color, scheme.secondaryContainer);
    expect(find.byKey(const Key('circleArchivedBanner')), findsOneWidget);
    final archiveIcon = tester.widget<Icon>(
      find.descendant(
        of: find.byKey(const Key('circleArchivedBanner')),
        matching: find.byIcon(Icons.archive),
      ),
    );
    expect(archiveIcon.color, scheme.onSecondaryContainer);
    await tester.scrollUntilVisible(
      find.text('الأعضاء'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    final membersTile = tester.widget<ListTile>(
      find
          .ancestor(
            of: find.text('الأعضاء'),
            matching: find.byType(ListTile),
          )
          .first,
    );
    // Material mirrors this directional icon once for RTL.
    expect((membersTile.trailing! as Icon).icon, Icons.chevron_right);
    await tester.scrollUntilVisible(
      find.byKey(const Key('openCircleChat')),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('المحادثة'), findsOneWidget);
  });

  testWidgets('CircleDetailScreen: keeps provider errors private',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((_) => StubAuthNotifier()),
          circleDetailProvider('circle-1')
              .overrideWith((_) => throw Exception('database secret')),
        ],
        child: const MaterialApp(
          home: CircleDetailScreen(circleId: 'circle-1'),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Could not load circle details'), findsOneWidget);
    expect(find.textContaining('database secret'), findsNothing);
  });

  testWidgets('CircleDetailScreen: shows branded loading while fetching',
      (tester) async {
    final completer = Completer<CircleResponse>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((_) => StubAuthNotifier()),
          circleDetailProvider('circle-1').overrideWith(
            (_) => completer.future,
          ),
        ],
        child: const MaterialApp(
          home: CircleDetailScreen(circleId: 'circle-1'),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(HalaqatyLoading), findsOneWidget);

    completer.complete(_circle());
    await tester.pumpAndSettle();
    expect(find.text('Circle details'), findsOneWidget);
  });

  testWidgets('CircleDetailScreen: retryable load error refetches on retry',
      (tester) async {
    var attempts = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((_) => StubAuthNotifier()),
          circleDetailProvider('circle-1').overrideWith((_) async {
            attempts++;
            if (attempts == 1) {
              throw DioException(
                requestOptions: RequestOptions(path: '/circles/circle-1'),
                type: DioExceptionType.connectionError,
              );
            }
            return _circle();
          }),
        ],
        child: const MaterialApp(
          home: CircleDetailScreen(circleId: 'circle-1'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Could not load circle details'), findsOneWidget);
    final retry = find.byKey(const Key('circleDetailRetry'));
    expect(retry, findsOneWidget);
    expect(tester.getSize(retry).height, greaterThanOrEqualTo(48));

    await tester.tap(retry);
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.text('Circle details'), findsOneWidget);
  });

  testWidgets('CircleDetailScreen: a 404 is terminal with no retry',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((_) => StubAuthNotifier()),
          circleDetailProvider('circle-1').overrideWith(
            (_) => throw DioException(
              requestOptions: RequestOptions(path: '/circles/circle-1'),
              response: Response<Map<String, dynamic>>(
                requestOptions: RequestOptions(path: '/circles/circle-1'),
                statusCode: 404,
              ),
            ),
          ),
        ],
        child: const MaterialApp(
          home: CircleDetailScreen(circleId: 'circle-1'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('This circle is no longer available'), findsOneWidget);
    expect(
        find.text('Retry is unavailable. Return to circles.'), findsOneWidget);
    expect(find.byKey(const Key('circleDetailRetry')), findsNothing);
    final exit = find.byKey(const Key('circleDetailExit'));
    expect(exit, findsOneWidget);
    expect(tester.getSize(exit).height, greaterThanOrEqualTo(48));
  });

  testWidgets(
      'CircleDetailScreen: archived circle keeps read-only chat and hides '
      'management and retirement', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          circleDetailProvider('circle-1').overrideWith(
            (_) => Future.value(_circle(isArchived: true)),
          ),
          circleMembersProvider('circle-1').overrideWith(
            (_) => Future.value([
              CircleMember(
                userId: 'teacher-1',
                displayName: 'Teacher',
                role: CircleRole.teacher,
                joinedAt: DateTime.utc(2026, 8, 1),
              ),
            ]),
          ),
        ],
        child: const MaterialApp(
          home: CircleDetailScreen(
            circleId: 'circle-1',
            currentUserId: 'teacher-1',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('circleArchivedBanner')), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const Key('openCircleChat')),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byKey(const Key('openCircleChat')), findsOneWidget);
    expect(find.byKey(const Key('openCircleManagement')), findsNothing);
    expect(find.byKey(const Key('openCircleRetirement')), findsNothing);
  });

  testWidgets('CircleDetailScreen: members entry opens CircleMembersScreen',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          circleDetailProvider('circle-1').overrideWith(
            (_) => Future.value(_circle()),
          ),
          circleMembersProvider('circle-1').overrideWith(
            (_) => Future.value([
              CircleMember(
                userId: 'teacher-1',
                displayName: 'Teacher',
                role: CircleRole.teacher,
                joinedAt: DateTime.utc(2026, 8, 1),
              ),
            ]),
          ),
        ],
        child: const MaterialApp(
          home: CircleDetailScreen(
            circleId: 'circle-1',
            currentUserId: 'teacher-1',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Members'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    final membersTile = find.ancestor(
      of: find.text('Members'),
      matching: find.byType(ListTile),
    );
    await tester.pumpAndSettle();
    await tester.tap(membersTile.first);
    await tester.pumpAndSettle();

    expect(find.byType(CircleMembersScreen), findsOneWidget);
  });

  for (final (role, isArchived, opensProgress) in [
    (CircleRole.teacher, false, true),
    (CircleRole.supervisor, true, true),
    (CircleRole.student, false, false),
  ]) {
    testWidgets(
        'CircleDetailScreen: progress and excuses are open to ${role.name}: '
        '$opensProgress', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith((_) => StubAuthNotifier()),
            circleDetailProvider('circle-1')
                .overrideWith((_) async => _circle(isArchived: isArchived)),
            circleMembersProvider('circle-1').overrideWith(
              (_) async => [
                CircleMember(
                  userId: 'user-1',
                  displayName: 'Member',
                  role: role,
                  joinedAt: DateTime.utc(2026, 8, 1),
                ),
              ],
            ),
          ],
          child: const MaterialApp(
            home: CircleDetailScreen(
                circleId: 'circle-1', currentUserId: 'user-1'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final entry = find.byKey(const Key('openCircleProgress'));
      final excuses = find.byKey(const Key('openCircleExcuses'));
      expect(entry, opensProgress ? findsOneWidget : findsNothing);
      expect(excuses, opensProgress ? findsOneWidget : findsNothing);
      if (!opensProgress) return;
      await tester.tap(entry);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final screen = tester
          .widget<CircleProgressScreen>(find.byType(CircleProgressScreen));
      expect((screen.circleId, screen.circleName), ('circle-1', 'Circle'));

      Navigator.of(tester.element(find.byType(CircleProgressScreen))).pop();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(excuses);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final list =
          tester.widget<CircleExcusesScreen>(find.byType(CircleExcusesScreen));
      expect((list.circleId, list.circleName, list.isArchived),
          ('circle-1', 'Circle', isArchived));
    });
  }

  for (final direction in TextDirection.values) {
    testWidgets(
        'CircleDetailScreen: sessions and staff entries fit 320dp at 200% text '
        '(${direction.name})', (tester) async {
      await useSmallPhone(tester);
      final sessions = _SessionListApi();
      await tester.pumpWidget(ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((_) => StubAuthNotifier()),
          circleDetailProvider('circle-1').overrideWith((_) async =>
              _circle(name: 'حلقة الفجر لتحفيظ القرآن الكريم للكبار')),
          circleMembersProvider('circle-1').overrideWith((_) async => [
                CircleMember(
                  userId: 'teacher-1',
                  displayName: 'Teacher',
                  role: CircleRole.teacher,
                  joinedAt: DateTime.utc(2026, 8, 1),
                ),
              ]),
          circleSessionsControllerProvider('circle-1')
              .overrideWith((_) => CircleSessionsController(
                    sessions,
                    () async => (token: 'token', sessionId: 'auth-session'),
                    circleId: 'circle-1',
                  )),
        ],
        child: HalaqatyTestApp(
          builder: largeText(direction),
          home: const CircleDetailScreen(
              circleId: 'circle-1', currentUserId: 'teacher-1'),
        ),
      ));
      await tester.pumpAndSettle();

      final create = find.byKey(const Key('circleSessionCreate'));
      await tester.scrollUntilVisible(create, 150,
          scrollable: find.byType(Scrollable).first);
      await expectReachable(tester, create);
      final title = tester.getSize(
          find.text(direction == TextDirection.rtl ? 'الجلسات' : 'Sessions'));
      expect(title.width, greaterThan(title.height),
          reason: 'the button must not squeeze the title to a letter a line');

      for (final key in [
        'circleSession-active',
        'circleSession-ended',
        'openCircleProgress',
        'openCircleExcuses',
      ]) {
        final entry = find.byKey(Key(key));
        await tester.scrollUntilVisible(entry, 150,
            scrollable: find.byType(Scrollable).first);
        await expectReachable(tester, entry);
      }
    });
  }

  testWidgets('CircleDetailScreen: management and retirement are reachable',
      (tester) async {
    // Tall viewport keeps every entry tile built in the lazy ListView —
    // with the Wave 5 schedule notice tile added, 600px no longer builds
    // the management tile for ensureVisible.
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          circleDetailProvider('circle-1').overrideWith(
            (_) => Future.value(_circle()),
          ),
          circleMembersProvider('circle-1').overrideWith(
            (_) => Future.value([
              CircleMember(
                userId: 'teacher-1',
                displayName: 'Teacher',
                role: CircleRole.teacher,
                joinedAt: DateTime.utc(2026, 8, 1),
              ),
            ]),
          ),
        ],
        child: const MaterialApp(
          home: CircleDetailScreen(
            circleId: 'circle-1',
            currentUserId: 'teacher-1',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The chat entry (F-004) sits above management and can push it below
    // the fold, so scroll it into view first — same as the retirement tile.
    await tester.ensureVisible(find.byKey(const Key('openCircleManagement')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('openCircleManagement')));
    await tester.pumpAndSettle();
    expect(find.byType(CircleManagementScreen), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('openCircleRetirement')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('openCircleRetirement')));
    await tester.pumpAndSettle();
    expect(find.byType(CircleRetirementScreen), findsOneWidget);
  });

  for (final (role, isArchived, isTold) in [
    (CircleRole.student, false, true),
    (CircleRole.student, true, false),
    (CircleRole.teacher, false, false),
    (CircleRole.supervisor, false, false),
  ]) {
    for (final rtl in [true, false]) {
      testWidgets(
          'the line about sharing reports: ${role.name}, archived '
          '$isArchived, ${rtl ? 'Arabic' : 'English'}: $isTold',
          (tester) async {
        await tester.pumpWidget(ProviderScope(
          overrides: [
            authControllerProvider.overrideWith(
                (_) => StubAuthNotifier(initialState: signedInAs('me'))),
            circleDetailProvider('circle-1').overrideWith(
                (_) => Future.value(_circle(isArchived: isArchived))),
            circleMembersProvider('circle-1').overrideWith((_) => Future.value([
                  CircleMember(
                    userId: 'me',
                    displayName: 'Me',
                    role: role,
                    joinedAt: DateTime.utc(2026, 8, 1),
                  ),
                ])),
          ],
          child: HalaqatyTestApp(
            builder: (_, child) => Directionality(
                textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
                child: child!),
            home: const CircleDetailScreen(circleId: 'circle-1'),
          ),
        ));
        await tester.pump();
        await tester.pump();
        expect(
            find.text(rtl
                ? 'قد يشارك المعلم أو المشرف ملخص جلساتك مع ولي أمرك.'
                : 'Your teacher or supervisor may share a summary of your '
                    'sessions with your parent.'),
            isTold ? findsOneWidget : findsNothing);
      });
    }
  }
}

class _SessionListApi extends SessionApiClient {
  _SessionListApi() : super(Dio());

  @override
  Future<List<SessionModel>> list({
    required String token,
    required String sessionId,
    required String circleId,
  }) async =>
      [
        for (final status in ['active', 'ended'])
          SessionModel(
            id: status,
            circleId: circleId,
            status: status,
            mediaMode: 'audio',
            participantCount: 12,
            isLocked: false,
            actualStart: DateTime.utc(2026, 12, 16, 17),
          ),
      ];
}

CircleResponse _circle({String name = 'Circle', bool isArchived = false}) =>
    CircleResponse(
      id: 'circle-1',
      name: name,
      inviteCode: 'HLQ-7X2K',
      inviteLink: 'https://halaqaty.app/join/HLQ-7X2K',
      isArchived: isArchived,
      createdAt: DateTime.utc(2026, 8, 1),
    );
