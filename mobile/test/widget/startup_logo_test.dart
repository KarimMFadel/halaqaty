import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/app/router.dart';
import 'package:halaqaty_mobile/core/design/logo_pen.dart';

void main() {
  testWidgets('the opening screen draws a large logo in the middle',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: HalaqatySplash()));
    expect(find.byKey(const Key('authInitializing')), findsOneWidget);
    expect(tester.widget<LogoPen>(find.byType(LogoPen)).size, 128);
    expect(tester.getCenter(find.byType(LogoPen)),
        tester.getCenter(find.byType(Scaffold)));
    expect(find.text('Opening the app...').hitTestable(), findsNothing);

    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Opening the app...').hitTestable(), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    expect(find.text('Opening is taking longer than usual...'), findsOneWidget);
  });
  testWidgets('without animations the opening logo is still', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: HalaqatySplash()),
    ));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(LogoPen), findsOneWidget);
    expect(tester.hasRunningAnimations, isFalse);
    expect(find.text('Opening the app...').hitTestable(), findsOneWidget);
  });
}
