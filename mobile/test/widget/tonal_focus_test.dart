import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';

void main() {
  for (final variant in [
    'filled',
    'tonal',
    'destructive',
    'destructive tonal'
  ]) {
    testWidgets('focused light $variant border contrasts with rendered fill',
        (tester) async {
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await tester.pumpWidget(MaterialApp(
        theme: halaqatyLightTheme(),
        home: Scaffold(body: Builder(builder: (context) {
          final scheme = Theme.of(context).colorScheme;
          final style = switch (variant) {
            'tonal' => ButtonStyle(side: tonalButtonFocusSide(context)),
            'destructive' => FilledButton.styleFrom(
                backgroundColor: scheme.error, foregroundColor: scheme.onError),
            'destructive tonal' => FilledButton.styleFrom(
                backgroundColor: scheme.errorContainer,
                foregroundColor: scheme.onErrorContainer),
            _ => null,
          };
          return variant.contains('tonal')
              ? FilledButton.tonal(
                  focusNode: focus,
                  style: style,
                  onPressed: () {},
                  child: const Text('Action'))
              : FilledButton(
                  focusNode: focus,
                  style: style,
                  onPressed: () {},
                  child: const Text('Action'));
        })),
      ));
      focus.requestFocus();
      await tester.pumpAndSettle();
      final material = tester.widget<Material>(find
          .descendant(
            of: find.byType(FilledButton),
            matching: find.byWidgetPredicate((widget) =>
                widget is Material && widget.shape is RoundedRectangleBorder),
          )
          .first);
      final side = (material.shape! as RoundedRectangleBorder).side;
      final values = [
        side.color.computeLuminance(),
        material.color!.computeLuminance()
      ]..sort();
      final ratio = (values.last + .05) / (values.first + .05);
      debugPrint('Rendered light $variant focus: $ratio');
      expect(side.width, greaterThanOrEqualTo(2));
      expect(ratio, greaterThanOrEqualTo(3));
    });
  }
  for (final destructive in [false, true]) {
    testWidgets(
        'focused dark ${destructive ? 'destructive' : 'tonal'} button has a visible border',
        (tester) async {
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await tester.pumpWidget(MaterialApp(
        theme: halaqatyDarkTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => FilledButton.tonal(
              style: destructive
                  ? FilledButton.styleFrom(
                      backgroundColor:
                          Theme.of(context).colorScheme.errorContainer,
                      foregroundColor:
                          Theme.of(context).colorScheme.onErrorContainer,
                    )
                  : ButtonStyle(side: tonalButtonFocusSide(context)),
              focusNode: focus,
              onPressed: () {},
              child: const Text('Tonal'),
            ),
          ),
        ),
      ));
      focus.requestFocus();
      await tester.pumpAndSettle();
      final material = tester.widget<Material>(find
          .descendant(
            of: find.byType(FilledButton),
            matching: find.byWidgetPredicate((widget) =>
                widget is Material && widget.shape is RoundedRectangleBorder),
          )
          .first);
      final border = (material.shape! as RoundedRectangleBorder).side.color;
      final fill = material.color!;
      final luminances = [border.computeLuminance(), fill.computeLuminance()]
        ..sort();
      final ratio = (luminances.last + .05) / (luminances.first + .05);
      debugPrint(
          'Rendered focus contrast (${destructive ? 'error' : 'tonal'}): $ratio');
      expect(ratio, greaterThanOrEqualTo(3));
    });
  }
  testWidgets('disabled tonal button does not gain focus', (tester) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(MaterialApp(
      theme: halaqatyDarkTheme(),
      home: Scaffold(
          body: Builder(
              builder: (context) => FilledButton.tonal(
                    focusNode: focus,
                    style: ButtonStyle(side: tonalButtonFocusSide(context)),
                    onPressed: null,
                    child: const Text('Disabled'),
                  ))),
    ));
    focus.requestFocus();
    await tester.pumpAndSettle();
    expect(focus.hasFocus, isFalse);
  });
}
