import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/app/welcome_screen.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/core/error_text.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';

import '../helpers/stub_auth_notifier.dart';

Widget _signedOut(Widget app, {String? errorMessage}) => ProviderScope(
      overrides: [
        authControllerProvider.overrideWith((_) => StubAuthNotifier()
          ..state = AuthState(
              status: AuthStatus.unauthenticated, errorMessage: errorMessage)),
      ],
      child: app,
    );

void main() {
  for (final rtl in [false, true]) {
    testWidgets('welcome exposes its wordmark once ($rtl)', (tester) async {
      final semantics = tester.ensureSemantics();

      await tester.pumpWidget(_signedOut(MaterialApp(
          home: Directionality(
        textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
        child: const WelcomeScreen(),
      ))));
      expect(find.byKey(const Key('signInEnded')), findsNothing);
      expect(find.bySemanticsLabel('Halaqaty'),
          rtl ? findsNothing : findsOneWidget);
      if (rtl) expect(find.bySemanticsLabel('حلقاتي'), findsOneWidget);
      semantics.dispose();
    });
  }
  testWidgets('standalone logo keeps its label', (tester) async {
    final semantics = tester.ensureSemantics();

    await tester.pumpWidget(const MaterialApp(home: HalaqatyLogo()));
    expect(find.bySemanticsLabel('Halaqaty'), findsOneWidget);
    semantics.dispose();
  });
  testWidgets('welcome actions remain reachable at 200 percent',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(_signedOut(
        errorMessage: sessionMissingErrorKey,
        MaterialApp(
            home: MediaQuery(
          data: const MediaQueryData(
              size: Size(320, 640), textScaler: TextScaler.linear(2)),
          child: const WelcomeScreen(),
        ))));
    expect(find.text('You have been signed out. Please sign in again.'),
        findsOneWidget);
    for (final key in ['openLogin', 'openRegister']) {
      final size = tester.getSize(find.byKey(Key(key)));
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
    }
    bool focused(String key) {
      final context = FocusManager.instance.primaryFocus?.context;
      if (context == null) return false;
      var found = false;
      context.visitAncestorElements((element) {
        if (element.widget.key == Key(key)) found = true;
        return !found;
      });
      return found;
    }

    for (var i = 0; i < 4 && !focused('openLogin'); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
    }
    expect(focused('openLogin'), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(focused('openRegister'), isTrue);
    expect(tester.takeException(), isNull);
  });
}
