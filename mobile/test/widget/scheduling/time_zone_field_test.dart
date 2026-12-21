import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/phone_time_zone.dart';
import 'package:halaqaty_mobile/features/scheduling/presentation/time_zone_field.dart';

import '../../helpers/floating_menu.dart';
import '../../helpers/small_phone.dart';

void main() {
  late String chosen;
  setUp(() => chosen = 'UTC');

  Future<void> pump(
    WidgetTester tester, {
    TextDirection direction = TextDirection.ltr,
    String? phone,
    TransitionBuilder? builder,
  }) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [phoneTimeZoneProvider.overrideWith((_) async => phone)],
      child: MaterialApp(
        builder: builder ??
            (_, child) =>
                Directionality(textDirection: direction, child: child!),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, setState) => SingleChildScrollView(
              child: TimeZoneField(
                value: chosen,
                onChanged: (zone) => setState(() => chosen = zone),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> openAtTop(WidgetTester tester) async {
    await openMenuField(tester, 'Time zone');
    tester.widget<ListView>(openMenu).controller!.jumpTo(0);
    await tester.pumpAndSettle();
  }

  testWidgets('suggests the phone zone first without choosing it',
      (tester) async {
    await pump(tester, phone: 'Asia/Riyadh');
    expect(menuValue(tester, 'Time zone'), 'Universal time');
    expect(chosen, 'UTC');

    await openAtTop(tester);
    final first = find.byKey(const Key('menuChoice-0'));
    expect(find.descendant(of: first, matching: find.text('Riyadh')),
        findsOneWidget);
    expect(
        find.descendant(of: first, matching: find.textContaining('Your phone')),
        findsOneWidget);

    await tester.tap(first);
    await tester.pumpAndSettle();
    expect(chosen, 'Asia/Riyadh');
    expect(menuValue(tester, 'Time zone'), 'Riyadh · UTC+3');
  });

  for (final (query, city, zone) in [
    ('القاهره', 'القاهرة', 'Africa/Cairo'),
    ('مكة', 'الرياض', 'Asia/Riyadh'),
    ('new york', 'New York', 'America/New_York'),
    ('Asia/Kuwait', 'الكويت', 'Asia/Kuwait'),
  ]) {
    testWidgets('finds $zone by "$query" in Arabic', (tester) async {
      await pump(tester, direction: TextDirection.rtl);
      await searchInMenu(tester, 'المنطقة الزمنية', query, city);
      expect(chosen, zone);
    });
  }

  for (final phone in [null, 'Mars/Olympus']) {
    testWidgets('has no suggestion when the phone answers $phone',
        (tester) async {
      await pump(tester, phone: phone);
      await openAtTop(tester);
      expect(find.byKey(const Key('menuChoice-0')), findsOneWidget);
      expect(find.textContaining('Your phone'), findsNothing);
    });
  }

  testWidgets('fits 320dp at 200% text', (tester) async {
    await useSmallPhone(tester);
    await pump(tester,
        phone: 'Africa/Cairo', builder: largeText(TextDirection.rtl));
    await openMenuField(tester, 'المنطقة الزمنية');
    expect(tester.takeException(), isNull);
  });
}
