import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/person_initial.dart';

Widget _app(Widget child, TextDirection direction) => MaterialApp(
      home: Directionality(
        textDirection: direction,
        child: Scaffold(body: Center(child: child)),
      ),
    );

void main() {
  for (final (direction, name, letter) in [
    (TextDirection.rtl, 'علي', 'ع'),
    (TextDirection.ltr, ' ali', 'A'),
  ]) {
    testWidgets('shows the first letter of the name (${direction.name})',
        (tester) async {
      await tester.pumpWidget(_app(PersonInitial(name), direction));

      expect(find.text(letter), findsOneWidget);
      expect(find.byIcon(Icons.person_outline), findsNothing);
    });
  }

  testWidgets('a person with no name gets a plain person icon', (tester) async {
    await tester.pumpWidget(_app(const PersonInitial(null), TextDirection.rtl));

    expect(find.byIcon(Icons.person_outline), findsOneWidget);
  });

  testWidgets('is hidden from screen readers; the name sits next to it',
      (tester) async {
    final handle = tester.ensureSemantics();
    await tester
        .pumpWidget(_app(const PersonInitial('Ali'), TextDirection.ltr));

    expect(find.bySemanticsLabel('A'), findsNothing);
    handle.dispose();
  });
}
