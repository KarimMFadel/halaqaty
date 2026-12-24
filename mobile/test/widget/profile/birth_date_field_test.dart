import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/profile/presentation/birth_date_field.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/floating_menu_field.dart';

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

  for (final (direction, month, longMonth, shortMonth) in [
    (TextDirection.rtl, 8, 'أغسطس', 'أغسطس'),
    (TextDirection.ltr, 9, 'September', 'Sep'),
  ]) {
    for (final (width, scale) in [(320.0, 1.0), (360.0, 1.0), (320.0, 2.0)]) {
      testWidgets(
          'shares one row at $width dp and ${scale}x text '
          '(${direction.name})', (tester) async {
        await useSmallPhone(tester);
        tester.view.physicalSize = Size(width, 640);
        await pump(tester,
            builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(scale)),
                  child:
                      Directionality(textDirection: direction, child: child!),
                ));

        void expectOneRow() {
          expect(tester.takeException(), isNull);
          final fields = [
            for (final field in [
              birthDayField,
              birthMonthField,
              birthYearField
            ])
              tester.getRect(field),
          ];
          final [day, month, year] = fields;
          expect({for (final field in fields) field.top}, hasLength(1));
          expect({for (final field in fields) field.height}, hasLength(1));
          expect(day.height, greaterThanOrEqualTo(48));
          expect(day.width, greaterThanOrEqualTo(48));
          expect(month.width, greaterThan(day.width));
          expect(day.expandToInclude(year).width, moreOrLessEquals(width - 48));
        }

        await chooseBirthDate(tester, 31, 8, 2000);
        expectOneRow();
        await chooseBirthMonth(tester, 2);
        expect(find.byType(MenuFieldMessage), findsOneWidget);
        expectOneRow();
        await chooseBirthDay(tester, 28);
        await chooseBirthMonth(tester, month);
        expectOneRow();

        final closed = scale == 1 ? longMonth : shortMonth;
        final value =
            find.descendant(of: birthMonthField, matching: find.text(closed));
        expect(value, findsOneWidget);
        expect(
            tester
                .getSemantics(find.bySemanticsLabel(
                    direction == TextDirection.rtl ? 'الشهر' : 'Month'))
                .value,
            longMonth);
      });
    }

    testWidgets(
        'an open list keeps full-size text on screen (${direction.name})',
        (tester) async {
      await useSmallPhone(tester);
      await pump(tester, builder: largeText(direction));
      for (final (field, text) in [
        (birthDayField, '1'),
        (
          birthMonthField,
          direction == TextDirection.rtl ? 'فبراير' : 'February'
        ),
        (birthYearField, '${DateTime.now().toUtc().year - 20}'),
      ]) {
        await tester.tap(field);
        await tester.pumpAndSettle();
        final choice = find.descendant(of: openMenu, matching: find.text(text));
        // An unscaled FittedBox paints its text at its own size.
        expect(tester.getRect(choice).height,
            moreOrLessEquals(tester.getSize(choice).height));
        final menu = tester.getRect(openMenu);
        expect(menu.left, greaterThanOrEqualTo(8));
        expect(menu.right, lessThanOrEqualTo(312));
        await tester.tap(choice);
        await tester.pumpAndSettle();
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
