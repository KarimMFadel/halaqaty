import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/profile/presentation/birth_date_field.dart';

import '../../helpers/birth_date.dart';
import '../../helpers/floating_menu.dart';
import '../../helpers/halaqaty_test_app.dart';
import '../../helpers/small_phone.dart';

void main() {
  late BirthDateParts parts;
  setUp(() => parts = const BirthDateParts());

  Future<void> pump(
    WidgetTester tester, {
    int? savedYear,
    TextDirection direction = TextDirection.ltr,
    TransitionBuilder? builder,
  }) async {
    await tester.pumpWidget(HalaqatyTestApp(
      builder: builder ??
          (_, child) => Directionality(textDirection: direction, child: child!),
      home: Scaffold(
        body: StatefulBuilder(
          builder: (_, setState) => SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: BirthDateField(
              parts: parts,
              savedYear: savedYear,
              onChanged: (next) => setState(() => parts = next),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  for (final (direction, message) in [
    (TextDirection.ltr, 'February 2001 has no day 31. Choose the day again.'),
    (
      TextDirection.rtl,
      'لا يوجد يوم 31 في فبراير 2001. اختر اليوم من جديد.',
    ),
  ]) {
    testWidgets(
        'clears a day the new month lacks and says so '
        '(${direction.name})', (tester) async {
      await pump(tester, direction: direction);
      await chooseBirthDate(tester, 31, 1, 2001);
      expect(parts.date, DateTime.utc(2001, 1, 31));

      await chooseBirthMonth(tester, 2);

      expect(parts.day, isNull);
      expect(parts.date, isNull);
      expect(find.text(message), findsOneWidget);
      expect(
        find.ancestor(
          of: find.text(message),
          matching: find.byWidgetPredicate((widget) =>
              widget is Semantics && widget.properties.liveRegion == true),
        ),
        findsOneWidget,
      );

      await chooseBirthDay(tester, 28);
      expect(find.text(message), findsNothing);
      expect(parts.date, DateTime.utc(2001, 2, 28));
    });
  }

  testWidgets('offers only the days of the chosen month', (tester) async {
    await pump(tester);
    await chooseBirthMonth(tester, 4);
    await tester.tap(birthDayField);
    await tester.pumpAndSettle();

    final list = tester.widget<ListView>(openMenu);
    list.controller!.jumpTo(list.controller!.position.maxScrollExtent);
    await tester.pumpAndSettle();

    expect(find.descendant(of: openMenu, matching: find.text('30')),
        findsOneWidget);
    expect(
        find.descendant(of: openMenu, matching: find.text('31')), findsNothing);
  });

  testWidgets('the year list opens among adult years and keeps every year',
      (tester) async {
    await pump(tester);
    await tester.tap(birthYearField);
    await tester.pumpAndSettle();
    final thisYear = DateTime.now().toUtc().year;
    Finder year(int year) =>
        find.descendant(of: openMenu, matching: find.text('$year'));
    expect(year(thisYear - 20).hitTestable(), findsOneWidget);

    final scroll = tester.widget<ListView>(openMenu).controller!..jumpTo(0);
    await tester.pumpAndSettle();
    expect(year(thisYear), findsOneWidget);
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(year(1900), findsOneWidget);
  });

  testWidgets('a saved account can clear a date it started', (tester) async {
    await pump(tester, savedYear: 1998);
    final clear = find.byKey(const Key('profileBirthDateClear'));
    expect(clear, findsNothing);

    await chooseBirthMonth(tester, 4);
    await tester.tap(clear);
    await tester.pumpAndSettle();

    expect(parts.isEmpty, isTrue);
    expect(clear, findsNothing);
  });

  testWidgets('screen readers hear each list and that it is empty',
      (tester) async {
    await pump(tester);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Day')),
      isSemantics(
        label: 'Day',
        value: 'Not chosen',
        isButton: true,
        hasTapAction: true,
      ),
    );
  });

  for (final (direction, width, month, isOneRow) in [
    (TextDirection.rtl, 360.0, 8, true),
    (TextDirection.rtl, 320.0, 8, false),
    (TextDirection.ltr, 393.0, 9, true),
    (TextDirection.ltr, 360.0, 9, false),
  ]) {
    testWidgets('fits a phone of $width dp (${direction.name})',
        (tester) async {
      await useSmallPhone(tester);
      tester.view.physicalSize = Size(width, 640);
      await pump(tester, direction: direction);
      await chooseBirthDate(tester, 28, month, 2000);

      expect(tester.takeException(), isNull);
      expect(
          tester.getTopLeft(birthDayField).dy ==
              tester.getTopLeft(birthYearField).dy,
          isOneRow);
      // One line of label and one of value: nothing wraps.
      for (final field in [birthDayField, birthMonthField, birthYearField]) {
        expect(tester.getSize(field).height, 56);
      }
    });
  }

  for (final direction in TextDirection.values) {
    testWidgets('works at 200% text above the keyboard (${direction.name})',
        (tester) async {
      await useSmallPhone(tester);
      await pump(tester, builder: largeText(direction));
      await openKeyboard(tester);
      await tester.ensureVisible(birthDayField);
      await tester.pumpAndSettle();
      await tester.tap(birthDayField);
      await tester.pumpAndSettle();

      final first = find.byKey(const Key('menuChoice-0'));
      expect(tester.getSize(first).height, greaterThanOrEqualTo(48));
      await tapReachable(tester, first);
      expect(parts.day, 1);
    });
  }
}
