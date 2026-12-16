import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/app/router.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';

void main() {
  testWidgets('splash animates the mark without delaying its loading state',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: HalaqatySplash()));
    expect(find.byKey(const Key('authInitializing')), findsOneWidget);
    expect(tester.widget<HalaqatyLogo>(find.byType(HalaqatyLogo)).size, 128);
    expect(find.byType(TweenAnimationBuilder<double>), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const Key('authInitializing')), findsOneWidget);
  });
  testWidgets('reduced motion shows the static mark immediately',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: HalaqatySplash()),
    ));
    expect(find.byType(HalaqatyLogo), findsOneWidget);
    expect(find.byType(TweenAnimationBuilder<double>), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byIcon(Icons.hourglass_empty), findsOneWidget);
    expect(find.bySemanticsLabel('Checking your session'), findsOneWidget);
    expect(find.byKey(const Key('authInitializing')), findsOneWidget);
  });
}
