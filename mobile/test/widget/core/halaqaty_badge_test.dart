import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';

import '../../helpers/halaqaty_test_app.dart';

void main() {
  testWidgets('an Arabic initial fits its tile at double text size',
      (tester) async {
    await tester.pumpWidget(HalaqatyTestApp(
      builder: (context, child) => MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2)),
        child: child!,
      ),
      home: const Scaffold(body: HalaqatyBadge.initial('جمال')),
    ));

    expect(
        tester
            .renderObject<RenderBox>(find.text('ج'))
            .getMaxIntrinsicHeight(40),
        lessThanOrEqualTo(40));
  });

  for (final brightness in Brightness.values) {
    testWidgets('an initial stays readable on its ${brightness.name} tile',
        (tester) async {
      await tester.pumpWidget(HalaqatyTestApp(
        brightness: brightness,
        home: const Scaffold(body: HalaqatyBadge.initial('Ahmed')),
      ));
      final letter = tester.widget<Text>(find.text('A')).style!.color!;
      final tile = tester.widget<DecoratedBox>(find.descendant(
          of: find.byType(HalaqatyBadge), matching: find.byType(DecoratedBox)));
      final fill = (tile.decoration as BoxDecoration).color!;
      final luminances = [letter.computeLuminance(), fill.computeLuminance()]
        ..sort();

      expect((luminances.last + .05) / (luminances.first + .05),
          greaterThanOrEqualTo(4.5));
    });

    test('the ${brightness.name} bar and dialog titles use the page color', () {
      final theme = brightness == Brightness.light
          ? halaqatyLightTheme()
          : halaqatyDarkTheme();
      final title = brightness == Brightness.light
          ? HalaqatyColors.primary
          : HalaqatyColors.onSurfaceDark;

      expect(theme.appBarTheme.titleTextStyle!.color, title);
      expect(theme.dialogTheme.titleTextStyle!.color, title);
      expect(theme.appBarTheme.titleTextStyle!.fontSize, 22);
      expect(theme.dialogTheme.titleTextStyle!.fontSize, 20);
      expect(theme.colorScheme.surfaceTint, Colors.transparent,
          reason: 'A tint recolors the bar once the page scrolls.');
    });
  }
}
