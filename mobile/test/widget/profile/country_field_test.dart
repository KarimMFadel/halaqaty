import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/country_names.dart';
import 'package:halaqaty_mobile/features/profile/presentation/country_field.dart';

import '../../helpers/floating_menu.dart';
import '../../helpers/halaqaty_test_app.dart';
import '../../helpers/small_phone.dart';

void main() {
  String? chosen;
  final form = GlobalKey<FormState>();
  setUp(() => chosen = null);

  Future<void> pump(
    WidgetTester tester, {
    TextDirection direction = TextDirection.ltr,
    TransitionBuilder? builder,
  }) async {
    await tester.pumpWidget(HalaqatyTestApp(
      builder: builder ??
          (_, child) => Directionality(textDirection: direction, child: child!),
      home: Scaffold(
        body: Form(
          key: form,
          child: StatefulBuilder(
            builder: (_, setState) => SingleChildScrollView(
              child: CountryField(
                code: chosen,
                onChanged: (code) => setState(() => chosen = code),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  test('names all 249 ISO 3166-1 countries in both languages', () {
    expect(countryNames, hasLength(249));
    for (final MapEntry(key: code, value: names) in countryNames.entries) {
      expect(code, matches(RegExp(r'^[A-Z]{2}$')));
      expect(names.ar.trim(), isNotEmpty, reason: code);
      expect(names.en.trim(), isNotEmpty, reason: code);
    }
    expect(countryNames['PS'], (ar: 'فلسطين', en: 'Palestine'));
  });

  for (final (direction, label, query, name, code) in [
    (TextDirection.ltr, 'Country', 'EGYPT', 'Egypt', 'EG'),
    (TextDirection.ltr, 'Country', 'مصر', 'Egypt', 'EG'),
    (TextDirection.ltr, 'Country', 'turkiye', 'Türkiye', 'TR'),
    (TextDirection.ltr, 'Country', 'cote d\'ivoire', 'Côte d’Ivoire', 'CI'),
    (TextDirection.ltr, 'Country', 'usa', 'United States', 'US'),
    (TextDirection.rtl, 'الدولة', 'egypt', 'مصر', 'EG'),
    (TextDirection.rtl, 'الدولة', 'اردن', 'الأردن', 'JO'),
    (TextDirection.rtl, 'الدولة', 'السعوديه', 'المملكة العربية السعودية', 'SA'),
    (TextDirection.rtl, 'الدولة', 'عمان', 'عُمان', 'OM'),
    (TextDirection.rtl, 'الدولة', 'فلسطين', 'فلسطين', 'PS'),
    (
      TextDirection.rtl,
      'الدولة',
      'الولايات المتحدة الامريكية',
      'الولايات المتحدة',
      'US'
    ),
  ]) {
    testWidgets('finds $code by "$query" (${direction.name})', (tester) async {
      await pump(tester, direction: direction);
      await searchInMenu(tester, label, query, name);
      expect(chosen, code);
      expect(menuValue(tester, label), name);
    });
  }

  for (final (direction, label, first, second) in [
    (TextDirection.ltr, 'Country', 'Afghanistan', 'Åland Islands'),
    (TextDirection.rtl, 'الدولة', 'إثيوبيا', 'أذربيجان'),
  ]) {
    testWidgets('sorts by letter, whatever its accent (${direction.name})',
        (tester) async {
      await pump(tester, direction: direction);
      await openMenuField(tester, label);
      for (final (index, name) in [first, second].indexed) {
        expect(
            find.descendant(
                of: find.byKey(Key('menuChoice-$index')),
                matching: find.text(name)),
            findsOneWidget);
      }
    });
  }

  testWidgets('opens at the saved country and shows only its name',
      (tester) async {
    chosen = 'SA';
    await pump(tester);
    expect(menuValue(tester, 'Country'), 'Saudi Arabia');

    await openMenuField(tester, 'Country');
    expect(find.descendant(of: openMenu, matching: find.text('Saudi Arabia')),
        findsOneWidget);
    expect(find.text('SA'), findsNothing);
  });

  testWidgets('an unknown saved code has a neutral name and stays saved',
      (tester) async {
    chosen = 'XK';
    await pump(tester);
    expect(menuValue(tester, 'Country'), 'Saved country, not in the list');
    expect(form.currentState!.validate(), isTrue);

    await openMenuField(tester, 'Country');
    await tester.tapAt(const Offset(5, 590));
    await tester.pumpAndSettle();
    expect(openMenu, findsNothing);
    expect(chosen, 'XK');
  });

  testWidgets('the missing-country message goes once a country is chosen',
      (tester) async {
    await pump(tester);
    expect(form.currentState!.validate(), isFalse);
    await tester.pumpAndSettle();
    expect(find.text('Country is required'), findsOneWidget);

    await searchInMenu(tester, 'Country', 'egypt', 'Egypt');
    expect(find.text('Country is required'), findsNothing);
  });

  for (final direction in TextDirection.values) {
    testWidgets(
        'searches above the keyboard at 320dp and 200% text '
        '(${direction.name})', (tester) async {
      await useSmallPhone(tester);
      await pump(tester, builder: largeText(direction));
      final rtl = direction == TextDirection.rtl;
      await openMenuField(tester, rtl ? 'الدولة' : 'Country');
      await openKeyboard(tester);
      await tester.enterText(find.byKey(const Key('menuSearch')), 'egypt');
      await tester.pumpAndSettle();
      final egypt = find.descendant(
          of: openMenu, matching: find.text(rtl ? 'مصر' : 'Egypt'));
      expect(tester.getSize(openMenu).height, greaterThanOrEqualTo(48));
      await tapReachable(tester, egypt);
      expect(chosen, 'EG');
    });
  }
}
