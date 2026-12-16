import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_members_screen.dart';

void main() {
  for (final direction in TextDirection.values) {
    for (final foreground in [
      const Color(0xff0f5627),
      const Color(0xff062b14)
    ]) {
      testWidgets('$direction $foreground avatar colors', (tester) async {
        final base = halaqatyLightTheme();
        final scheme =
            base.colorScheme.copyWith(onPrimaryContainer: foreground);
        await tester.pumpWidget(ProviderScope(
          overrides: [
            circleMembersProvider('circle-1').overrideWith((ref) async => [
                  CircleMember(
                      userId: 'u1',
                      displayName: 'Ahmed',
                      role: CircleRole.student,
                      joinedAt: DateTime(2023)),
                ]),
            circleDetailProvider('circle-1')
                .overrideWith((ref) async => CircleResponse(
                      id: 'circle-1',
                      name: 'Test Circle',
                      inviteCode: '12345',
                      inviteLink: 'link',
                      createdAt: DateTime(2023),
                      isArchived: false,
                    )),
          ],
          child: MaterialApp(
              theme: base.copyWith(colorScheme: scheme),
              home: Directionality(
                  textDirection: direction,
                  child: const CircleMembersScreen(circleId: 'circle-1'))),
        ));
        await tester.pumpAndSettle();
        final avatar = find.byType(CircleAvatar);
        expect(avatar, findsOneWidget);
        final container = tester.widget<AnimatedContainer>(find
            .descendant(of: avatar, matching: find.byType(AnimatedContainer))
            .first);
        final background = (container.decoration! as BoxDecoration).color!;
        final label = find.descendant(of: avatar, matching: find.text('A'));
        final textColor =
            DefaultTextStyle.of(tester.element(label)).style.color!;
        final l1 = textColor.computeLuminance();
        final l2 = background.computeLuminance();
        final contrast =
            (l1 > l2 ? (l1 + .05) / (l2 + .05) : (l2 + .05) / (l1 + .05));
        debugPrint(
            'AVATAR $direction input=$foreground foreground=$textColor background=$background contrast=${contrast.toStringAsFixed(2)}');
        expect(textColor, foreground);
        expect(background, scheme.primaryContainer);
      });
    }
  }
  testWidgets('dark member initial uses green accent', (tester) async {
    final theme = halaqatyDarkTheme();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        circleMembersProvider('circle-1').overrideWith((ref) async => [
              CircleMember(
                  userId: 'u1',
                  displayName: 'Ahmed',
                  role: CircleRole.student,
                  joinedAt: DateTime(2023))
            ]),
        circleDetailProvider('circle-1').overrideWith((ref) async =>
            CircleResponse(
                id: 'circle-1',
                name: 'Test Circle',
                inviteCode: '12345',
                inviteLink: 'link',
                createdAt: DateTime(2023),
                isArchived: false)),
      ],
      child: MaterialApp(
          theme: theme, home: const CircleMembersScreen(circleId: 'circle-1')),
    ));
    await tester.pumpAndSettle();
    final avatar = tester.widget<CircleAvatar>(find.byType(CircleAvatar));
    expect(avatar.foregroundColor, theme.colorScheme.primary);
    expect(avatar.backgroundColor, theme.colorScheme.primaryContainer);
  });
}
