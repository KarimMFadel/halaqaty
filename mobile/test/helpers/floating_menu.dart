import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/floating_menu_field.dart';

import '../widget/progress/progress_test_app.dart';

/// The list of the open menu.
final openMenu = find.byWidgetPredicate((widget) =>
    widget is ListView && widget.itemExtent != null && widget.shrinkWrap);

/// The menu field called [label], such as "To Ayah".
Finder menuField(String label) => find.byWidgetPredicate(
    (widget) => widget is FloatingMenuField && widget.label == label);

String menuValue(WidgetTester tester, String label) => tester
    .widget<FloatingMenuField>(menuField(label))
    .value
    .replaceAll(RegExp('[\u2066-\u2069]'), '');

Future<void> openMenuField(WidgetTester tester, String label) async {
  await tester.ensureVisible(menuField(label));
  await tester.pumpAndSettle();
  await tester.tap(menuField(label));
  await tester.pumpAndSettle();
}

/// Scrolls the open menu to [title] and taps it.
Future<void> chooseInOpenMenu(WidgetTester tester, String title) async {
  tester.widget<ListView>(openMenu).controller!.jumpTo(0);
  await tester.pumpAndSettle();
  final choice = find.descendant(of: openMenu, matching: visibleText(title));
  await tester.scrollUntilVisible(
    choice,
    100,
    scrollable:
        find.descendant(of: openMenu, matching: find.byType(Scrollable)),
    maxScrolls: 200,
  );
  await tester.pumpAndSettle();
  await tester.tap(choice);
  await tester.pumpAndSettle();
}

Future<void> chooseInMenu(
    WidgetTester tester, String label, String title) async {
  await openMenuField(tester, label);
  await chooseInOpenMenu(tester, title);
}

/// Opens the menu called [label], searches it for [query], and taps [title].
Future<void> searchInMenu(
    WidgetTester tester, String label, String query, String title) async {
  await openMenuField(tester, label);
  await tester.enterText(find.byKey(const Key('menuSearch')), query);
  await tester.pumpAndSettle();
  await tester
      .tap(find.descendant(of: openMenu, matching: visibleText(title)).first);
  await tester.pumpAndSettle();
}

/// Opens the menu under [field] and taps its choice at [index].
Future<void> chooseMenuIndex(
    WidgetTester tester, Finder field, int index) async {
  await tester.ensureVisible(field);
  await tester.pumpAndSettle();
  await tester.tap(field);
  await tester.pumpAndSettle();
  final list = tester.widget<ListView>(openMenu);
  final position = list.controller!.position;
  list.controller!
      .jumpTo((index * list.itemExtent!).clamp(0.0, position.maxScrollExtent));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(Key('menuChoice-$index')));
  await tester.pumpAndSettle();
}
