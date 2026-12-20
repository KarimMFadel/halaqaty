import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The smallest supported phone, in logical pixels.
const smallPhone = Size(320, 640);

/// Shows the test on a [smallPhone] with the app's own fonts.
///
/// The default test font is much wider than the app's, so it reports overflows
/// that no person can see.
Future<void> useSmallPhone(WidgetTester tester) async {
  for (final (family, weights) in [
    ('Cairo', ['Regular', 'Bold']),
    ('Poppins', ['Regular', 'SemiBold', 'Bold']),
  ]) {
    final loader = FontLoader(family);
    for (final weight in weights) {
      loader.addFont(rootBundle.load('assets/fonts/$family-$weight.ttf'));
    }
    await loader.load();
  }
  tester.view.physicalSize = smallPhone;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Opens a keyboard that covers [height] of the small phone.
Future<void> openKeyboard(WidgetTester tester, {double height = 280}) async {
  tester.view.viewInsets =
      FakeViewPadding(bottom: height * tester.view.devicePixelRatio);
  addTearDown(tester.view.resetViewInsets);
  await tester.pumpAndSettle();
}

/// Shows the app in [direction] with text at 200%, dialogs included.
TransitionBuilder largeText(TextDirection direction) =>
    (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: Directionality(textDirection: direction, child: child!),
        );

/// Expects no overflow so far, and that a person can scroll to [action] and
/// tap it above the keyboard.
Future<void> expectReachable(WidgetTester tester, Finder action) async {
  expect(tester.takeException(), isNull);
  await tester.ensureVisible(action);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
  expect(action.hitTestable(), findsOneWidget);
  final keyboardTop = tester.binding.renderViews.single.size.height -
      tester.view.viewInsets.bottom / tester.view.devicePixelRatio;
  expect(tester.getCenter(action).dy, lessThan(keyboardTop),
      reason: 'the keyboard covers $action');
}

/// [expectReachable], then taps [action].
Future<void> tapReachable(WidgetTester tester, Finder action) async {
  await expectReachable(tester, action);
  await tester.tap(action);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}
