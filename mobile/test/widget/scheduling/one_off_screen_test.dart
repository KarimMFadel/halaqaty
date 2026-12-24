import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/scheduling/application/calendar_controller.dart';
import 'package:halaqaty_mobile/features/scheduling/data/calendar_api_client.dart';
import 'package:halaqaty_mobile/features/scheduling/presentation/one_off_screen.dart';

import '../../helpers/floating_menu.dart';

void main() {
  for (final (direction, title) in [
    (TextDirection.rtl, 'جلسة الحلقة'),
    (TextDirection.ltr, 'Circle Session'),
  ]) {
    testWidgets('the default title follows the language: $title',
        (tester) async {
      await tester.pumpWidget(
          _screen(now: DateTime.utc(2026, 10, 6, 17), direction: direction));

      expect(find.text(title), findsOneWidget);
    });
  }

  testWidgets('invalid start time does not crash end-time validation',
      (tester) async {
    await tester.pumpWidget(_screen(now: DateTime.utc(2026, 10, 6, 17)));
    await tester.enterText(find.byKey(const Key('oneOffStart')), 'bad-time');
    await tester.tap(find.byKey(const Key('oneOffCreate')));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Enter a valid time'), findsOneWidget);
  });

  testWidgets('rejects a start date before today in the planning timezone',
      (tester) async {
    await tester.pumpWidget(_screen(now: DateTime.utc(2026, 10, 6, 17)));
    await tester.enterText(find.byKey(const Key('oneOffDate')), '2026-10-05');
    await tester.tap(find.byKey(const Key('oneOffCreate')));
    await tester.pumpAndSettle();

    expect(find.text('Start date must be today or later'), findsOneWidget);
  });

  testWidgets('rejects a past start time on today in the planning timezone',
      (tester) async {
    await tester.pumpWidget(_screen(now: DateTime.utc(2026, 10, 6, 19)));
    await tester.tap(find.byKey(const Key('oneOffCreate')));
    await tester.pumpAndSettle();

    expect(find.text('Start time must be now or later'), findsOneWidget);
  });

  testWidgets('a chosen time zone decides whether the start has passed',
      (tester) async {
    await tester.pumpWidget(_screen(now: DateTime.utc(2026, 10, 6, 17)));
    await searchInMenu(tester, 'Time zone', 'riyadh', 'Riyadh');
    await tester.ensureVisible(find.byKey(const Key('oneOffCreate')));
    await tester.tap(find.byKey(const Key('oneOffCreate')));
    await tester.pumpAndSettle();

    // 18:00 has passed in Riyadh, where it is 20:00.
    expect(find.text('Start time must be now or later'), findsOneWidget);
  });

  for (final rtl in [false, true]) {
    testWidgets('an edit of a changed or started session says so, rtl: $rtl',
        (tester) async {
      Object? sent;
      final dio = Dio(BaseOptions(baseUrl: 'http://localhost'))
        ..interceptors.add(InterceptorsWrapper(
          onRequest: (options, handler) {
            sent = options.data;
            handler.reject(DioException(
                requestOptions: options,
                response: Response<Map<String, dynamic>>(
                    requestOptions: options,
                    statusCode: 409,
                    data: {
                      'error': {'code': 'conflict'}
                    })));
          },
        ));
      await tester.pumpWidget(ProviderScope(
        overrides: [
          oneOffControllerProvider.overrideWith((ref, circleId) =>
              OneOffController(CalendarApiClient(dio),
                  () async => (token: 't', sessionId: 's'), circleId)),
        ],
        child: MaterialApp(
          home: Directionality(
            textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
            child: OneOffScreen.edit(
              editing: CalendarItem(
                occurrenceKey: 'one-1',
                sessionId: 'one-1',
                version: 3,
                viewerRole: 'teacher',
                circleId: 'circle-1',
                circleName: 'Tajweed Circle',
                title: 'Circle Session',
                startsAt: DateTime.utc(2026, 10, 7, 15),
                endsAt: DateTime.utc(2026, 10, 7, 16),
                planningTimezone: 'UTC',
                state: 'scheduled',
              ),
              now: () => DateTime.utc(2026, 10, 6, 17),
            ),
          ),
        ),
      ));
      expect(find.text(rtl ? 'جلسة الحلقة' : 'Circle Session'), findsOneWidget);
      await tester.tap(find.byKey(const Key('oneOffSave')));
      await tester.pumpAndSettle();

      // The default title is stored in one form, whatever the language.
      expect(((sent! as Map)['plan'] as Map)['title'], 'Circle Session');

      expect(
          find.text(rtl
              ? 'تغيرت الجلسة أو بدأت. ارجع إلى التقويم وحاول مرة أخرى.'
              : 'The session changed or has started. Go back to the calendar and try again.'),
          findsOneWidget);
      expect(find.byType(OneOffScreen), findsOneWidget);
    });
  }
}

Widget _screen(
        {required DateTime now, TextDirection direction = TextDirection.ltr}) =>
    ProviderScope(
      child: MaterialApp(
        builder: (_, child) =>
            Directionality(textDirection: direction, child: child!),
        home: OneOffScreen(
          circleId: 'circle-1',
          circleName: 'Tajweed Circle',
          initialTimezone: 'UTC',
          now: () => now,
        ),
      ),
    );
