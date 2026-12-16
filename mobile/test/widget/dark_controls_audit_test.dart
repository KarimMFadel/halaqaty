import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';

double contrast(Color a, Color b) {
  final values = [a.computeLuminance(), b.computeLuminance()]..sort();
  return (values.last + 0.05) / (values.first + 0.05);
}

void main() {
  test(
      'dark navigation icons and labels contrast with their actual theme fills',
      () {
    final theme = halaqatyDarkTheme();
    final nav = theme.navigationBarTheme;
    final pairs = {
      'selected icon': (
        nav.iconTheme!.resolve({WidgetState.selected})!.color!,
        nav.indicatorColor!
      ),
      'unselected icon': (
        nav.iconTheme!.resolve({})!.color!,
        nav.backgroundColor!
      ),
      'selected label': (
        nav.labelTextStyle!.resolve({WidgetState.selected})!.color!,
        nav.backgroundColor!
      ),
      'unselected label': (
        nav.labelTextStyle!.resolve({})!.color!,
        nav.backgroundColor!
      ),
    };
    for (final pair in pairs.entries) {
      final ratio = contrast(pair.value.$1, pair.value.$2);
      expect(ratio, greaterThanOrEqualTo(pair.key.contains('icon') ? 3 : 4.5));
    }
  });

  testWidgets('dark segment text and selection remain accessible when switched',
      (tester) async {
    final semantics = tester.ensureSemantics();
    var selected = <int>{1};
    await tester.pumpWidget(MaterialApp(
      theme: halaqatyDarkTheme(),
      home: Scaffold(
        body: StatefulBuilder(builder: (context, setState) {
          return SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 1, label: Text('Weekly')),
              ButtonSegment(value: 2, label: Text('Biweekly')),
            ],
            selected: selected,
            onSelectionChanged: (value) => setState(() => selected = value),
          );
        }),
      ),
    ));
    void expectReadable(String text) {
      final label = find.text(text);
      final textColor = DefaultTextStyle.of(tester.element(label)).style.color!;
      final material = tester.widget<Material>(find
          .ancestor(
            of: label,
            matching: find.byWidgetPredicate((widget) =>
                widget is Material &&
                widget.color != null &&
                widget.color!.a > 0),
          )
          .first);
      expect(contrast(textColor, material.color!), greaterThanOrEqualTo(4.5));
    }

    expectReadable('Weekly');
    expect(
        tester
            .getSemantics(find.text('Weekly'))
            .getSemanticsData()
            .flagsCollection
            .isSelected
            .toBoolOrNull(),
        isTrue);
    expect(
        tester
            .getSemantics(find.text('Biweekly'))
            .getSemanticsData()
            .flagsCollection
            .isSelected
            .toBoolOrNull(),
        isFalse);
    await tester.tap(find.text('Biweekly'));
    await tester.pumpAndSettle();
    expectReadable('Biweekly');
    expect(
        tester
            .getSemantics(find.text('Weekly'))
            .getSemanticsData()
            .flagsCollection
            .isSelected
            .toBoolOrNull(),
        isFalse);
    expect(
        tester
            .getSemantics(find.text('Biweekly'))
            .getSemanticsData()
            .flagsCollection
            .isSelected
            .toBoolOrNull(),
        isTrue);
    semantics.dispose();
  });
}
