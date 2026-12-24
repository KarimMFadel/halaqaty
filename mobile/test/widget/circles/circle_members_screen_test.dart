import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_members_screen.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';

import '../../helpers/stub_auth_notifier.dart';

void main() {
  Widget createWidgetUnderTest({
    required List<Override> overrides,
    TextDirection textDirection = TextDirection.rtl,
  }) {
    return ProviderScope(
      overrides: [
        authControllerProvider.overrideWith((_) => StubAuthNotifier()),
        ...overrides,
      ],
      child: MaterialApp(
        theme: halaqatyLightTheme(),
        home: Directionality(
          textDirection: textDirection,
          child: const CircleMembersScreen(circleId: 'circle-1'),
        ),
      ),
    );
  }

  testWidgets(
      'a page opened after an offline start knows the reader once the user loads',
      (tester) async {
    final auth = StubAuthNotifier()..becomeAuthenticated('session-1');
    await tester.pumpWidget(createWidgetUnderTest(overrides: [
      authControllerProvider.overrideWith((_) => auth),
      circleMembersProvider('circle-1').overrideWith((_) async => [
            for (final id in ['me', 'u2'])
              CircleMember(
                userId: id,
                displayName: id,
                role: CircleRole.teacher,
                joinedAt: DateTime(2023),
              ),
          ]),
      circleDetailProvider('circle-1')
          .overrideWith((_) async => _mockCircle(isArchived: false)),
    ]));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('personSafetyMenu-u2')), findsNothing);

    auth.learnUser(BackendUser(
        id: 'me',
        firebaseUid: 'fb-me',
        preferredLanguage: 'ar',
        createdAt: DateTime(2023)));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('personSafetyMenu-u2')), findsOneWidget);
    expect(find.byKey(const Key('personSafetyMenu-me')), findsNothing);
  });

  testWidgets('displays loading state initially', (tester) async {
    final completer = Completer<List<CircleMember>>();
    await tester.pumpWidget(createWidgetUnderTest(
      overrides: [
        circleMembersProvider('circle-1')
            .overrideWith((ref) => completer.future),
        circleDetailProvider('circle-1').overrideWith((ref) => Future.value(
              _mockCircle(isArchived: false),
            )),
      ],
    ));

    expect(find.byKey(const Key('circleMembersLoading')), findsOneWidget);
    completer.complete([]);
  });

  testWidgets('displays error state', (tester) async {
    await tester.pumpWidget(createWidgetUnderTest(
      overrides: [
        circleMembersProvider('circle-1')
            .overrideWith((ref) => throw Exception('Network error')),
        circleDetailProvider('circle-1').overrideWith(
          (ref) => Future.value(_mockCircle(isArchived: false)),
        ),
      ],
    ));

    await tester.pump();

    expect(find.textContaining('حدث خطأ أثناء تحميل الأعضاء'), findsOneWidget);
    expect(find.textContaining('Network error'), findsNothing);
    expect(find.byKey(const Key('circleMembersRetry')), findsOneWidget);
  });

  testWidgets('displays members with correct roles', (tester) async {
    final members = [
      CircleMember(
        userId: 'u1',
        displayName: 'أحمد',
        role: CircleRole.student,
        joinedAt: DateTime(2023, 1, 1),
      ),
      CircleMember(
        userId: 'u2',
        displayName: 'محمد',
        role: CircleRole.teacher,
        joinedAt: DateTime(2023, 1, 2),
      ),
    ];

    await tester.pumpWidget(createWidgetUnderTest(
      overrides: [
        circleMembersProvider('circle-1')
            .overrideWith((ref) => Future.value(members)),
        circleDetailProvider('circle-1').overrideWith(
          (ref) => Future.value(_mockCircle(isArchived: false)),
        ),
      ],
    ));

    await tester.pump();

    expect(find.text('أحمد'), findsOneWidget);
    expect(find.text('محمد'), findsOneWidget);
    expect(find.text('طالب'), findsOneWidget);
    expect(find.text('معلم'), findsOneWidget);
    final scheme = halaqatyLightTheme().colorScheme;
    final roleChipFinder = find.byType(Chip).first;
    final roleChip = tester.widget<Chip>(roleChipFinder);
    final roleLabel = tester.widget<Text>(
      find.descendant(of: roleChipFinder, matching: find.byType(Text)).first,
    );
    expect(roleChip.backgroundColor, scheme.surfaceContainerHighest);
    expect(roleLabel.style?.color, scheme.onSurfaceVariant);
  });

  for (final direction in [TextDirection.rtl, TextDirection.ltr]) {
    testWidgets('member initials preserve complete characters ($direction)',
        (tester) async {
      final members = [
        CircleMember(
            userId: 'u1',
            displayName: '😀 User',
            role: CircleRole.student,
            joinedAt: DateTime(2023)),
        CircleMember(
            userId: 'u2',
            displayName: 'أَحمد',
            role: CircleRole.student,
            joinedAt: DateTime(2023)),
        CircleMember(
            userId: 'u3',
            displayName: '',
            role: CircleRole.student,
            joinedAt: DateTime(2023)),
      ];
      await tester.pumpWidget(createWidgetUnderTest(
        textDirection: direction,
        overrides: [
          circleMembersProvider('circle-1')
              .overrideWith((ref) async => members),
          circleDetailProvider('circle-1')
              .overrideWith((ref) async => _mockCircle(isArchived: false)),
        ],
      ));
      await tester.pumpAndSettle();
      final initials = tester
          .widgetList<Text>(find.descendant(
            of: find.byType(HalaqatyBadge),
            matching: find.byType(Text),
          ))
          .map((text) => text.data)
          .toList();
      expect(initials, ['😀', 'أَ', '?']);
    });
  }

  testWidgets('displays archived warning if circle is archived',
      (tester) async {
    await tester.pumpWidget(createWidgetUnderTest(
      overrides: [
        circleMembersProvider('circle-1')
            .overrideWith((ref) => Future.value([])),
        circleDetailProvider('circle-1').overrideWith(
          (ref) => Future.value(_mockCircle(isArchived: true)),
        ),
      ],
    ));

    await tester.pumpAndSettle();

    expect(
        find.byKey(const Key('circleArchivedReadOnlyBanner')), findsOneWidget);
    expect(
      find.textContaining('الحلقة مؤرشفة. لا يمكن تعديل الأعضاء.'),
      findsOneWidget,
    );
    final scheme = halaqatyLightTheme().colorScheme;
    final banner = tester.widget<Container>(
      find.byKey(const Key('circleArchivedReadOnlyBanner')),
    );
    expect(banner.color, scheme.secondaryContainer);
    expect(
      tester.widget<Icon>(find.byIcon(Icons.archive)).color,
      scheme.onSecondaryContainer,
    );
  });

  testWidgets('RTL directionality and semantics are applied', (tester) async {
    final semantics = tester.ensureSemantics();
    final members = [
      CircleMember(
        userId: 'u1',
        displayName: 'أحمد',
        role: CircleRole.student,
        joinedAt: DateTime(2023, 1, 1),
      ),
    ];

    await tester.pumpWidget(createWidgetUnderTest(
      overrides: [
        circleMembersProvider('circle-1')
            .overrideWith((ref) => Future.value(members)),
        circleDetailProvider('circle-1').overrideWith(
          (ref) => Future.value(_mockCircle(isArchived: false)),
        ),
      ],
    ));

    await tester.pump();

    final screenContext = tester.element(find.byType(CircleMembersScreen));
    expect(Directionality.of(screenContext), TextDirection.rtl);
    expect(
      find.byWidgetPredicate((widget) =>
          widget is Semantics &&
          widget.properties.label == 'دور العضو أحمد: طالب'),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('uses LTR labels when the app direction is LTR', (tester) async {
    await tester.pumpWidget(createWidgetUnderTest(
      textDirection: TextDirection.ltr,
      overrides: [
        circleMembersProvider('circle-1').overrideWith(
          (ref) => Future.value([
            CircleMember(
              userId: 'u1',
              displayName: 'Ahmed',
              role: CircleRole.student,
              joinedAt: DateTime(2023, 1, 1),
            ),
          ]),
        ),
        circleDetailProvider('circle-1').overrideWith(
          (ref) => Future.value(_mockCircle(isArchived: false)),
        ),
      ],
    ));
    await tester.pump();

    expect(find.text('Circle members'), findsOneWidget);
    expect(find.text('Student'), findsOneWidget);
    expect(find.textContaining('Joined:'), findsOneWidget);
  });

  for (final direction in [TextDirection.rtl, TextDirection.ltr]) {
    testWidgets(
        'T104: other members can be reported or blocked, not oneself '
        '($direction)', (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          circleMembersProvider('circle-1').overrideWith((ref) async => [
                CircleMember(
                  userId: 'me',
                  displayName: 'Me',
                  role: CircleRole.student,
                  joinedAt: DateTime(2023, 1, 1),
                ),
                CircleMember(
                  userId: 'u2',
                  displayName: 'Maryam',
                  role: CircleRole.student,
                  joinedAt: DateTime(2023, 1, 2),
                ),
              ]),
          circleDetailProvider('circle-1')
              .overrideWith((ref) async => _mockCircle(isArchived: false)),
        ],
        child: MaterialApp(
          theme: halaqatyLightTheme(),
          home: Directionality(
            textDirection: direction,
            child: const CircleMembersScreen(
                circleId: 'circle-1', currentUserId: 'me'),
          ),
        ),
      ));
      await tester.pump();

      expect(find.byKey(const Key('personSafetyMenu-u2')), findsOneWidget);
      expect(find.byKey(const Key('personSafetyMenu-me')), findsNothing);
    });
  }
}

CircleResponse _mockCircle({required bool isArchived}) {
  return CircleResponse(
    id: 'circle-1',
    name: 'Test Circle',
    inviteCode: '12345',
    inviteLink: 'link',
    createdAt: DateTime(2023, 1, 1),
    isArchived: isArchived,
  );
}
