import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'floating_menu.dart';

final birthDayField = find.byKey(const Key('profileBirthDayField'));
final birthMonthField = find.byKey(const Key('profileBirthMonthField'));
final birthYearField = find.byKey(const Key('profileBirthYearField'));

/// The year list starts at the current year and goes back.
Future<void> chooseBirthYear(WidgetTester tester, int year) =>
    chooseMenuIndex(tester, birthYearField, DateTime.now().toUtc().year - year);

Future<void> chooseBirthMonth(WidgetTester tester, int month) =>
    chooseMenuIndex(tester, birthMonthField, month - 1);

Future<void> chooseBirthDay(WidgetTester tester, int day) =>
    chooseMenuIndex(tester, birthDayField, day - 1);

/// Chooses a date of birth the way a person does, from the three lists.
Future<void> chooseBirthDate(
    WidgetTester tester, int day, int month, int year) async {
  await chooseBirthYear(tester, year);
  await chooseBirthMonth(tester, month);
  await chooseBirthDay(tester, day);
}
