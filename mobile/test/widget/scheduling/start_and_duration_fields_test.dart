import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/scheduling/presentation/start_and_duration_fields.dart';

import '../../helpers/floating_menu.dart';
import '../../helpers/small_phone.dart';

const _typed = Key('durationMinutesField');

void main() {
  group('the end time', () {
    for (final (minutes, english, arabic) in [
      (60, 'Ends at 00:30 the next day', 'تنتهي الساعة 00:30 في اليوم التالي'),
      (15, 'Ends at 23:45', 'تنتهي الساعة 23:45'),
      (30, 'Ends at 00:00 the next day', 'تنتهي الساعة 00:00 في اليوم التالي'),
      (
        1440,
        'Ends at 23:30 the next day',
        'تنتهي الساعة 23:30 في اليوم التالي'
      ),
      (2880, 'Ends at 23:30, 2 days later', 'تنتهي الساعة 23:30 بعد يومين'),
      (4320, 'Ends at 23:30, 3 days later', 'تنتهي الساعة 23:30 بعد 3 أيام'),
      (
        44640,
        'Ends at 23:30, 31 days later',
        'تنتهي الساعة 23:30 بعد 31 يوماً'
      ),
    ]) {
      testWidgets('$minutes minutes after 23:30', (tester) async {
        const start = TimeOfDay(hour: 23, minute: 30);
        await tester.pumpWidget(_Form(start: start, duration: '$minutes'));
        expect(find.text(english), findsOneWidget);
        await tester
            .pumpWidget(_Form(start: start, duration: '$minutes', rtl: true));
        expect(find.text(arabic), findsOneWidget);
      });
    }
  });

  testWidgets('a ready duration is chosen in place', (tester) async {
    await tester.pumpWidget(const _Form(duration: '60'));
    expect(menuValue(tester, 'Duration'), '1 hour');

    await openMenuField(tester, 'Duration');
    expect(find.text('30 minutes').hitTestable(), findsOneWidget);
    expect(find.text('Other').hitTestable(), findsOneWidget);
    await tester.tapAt(const Offset(5, 590));
    await tester.pumpAndSettle();

    await chooseInMenu(tester, 'Duration', '1.5 hours');

    expect(_form(tester).duration, '90');
    expect(find.text('Ends at 19:30'), findsOneWidget);
    expect(find.byKey(_typed), findsNothing);
  });

  testWidgets('large text keeps every choice in view where there is room',
      (tester) async {
    await useSmallPhone(tester);
    tester.view.physicalSize = const Size(360, 860);
    await tester.pumpWidget(const _Form(duration: '30', scale: 2));
    await openMenuField(tester, 'Duration');
    expect(find.text('Other').hitTestable(), findsOneWidget);
  });

  testWidgets('another duration is typed, also in Arabic digits',
      (tester) async {
    await tester.pumpWidget(const _Form(duration: '60', rtl: true));
    await chooseInMenu(tester, 'المدة', 'مدة أخرى');
    // Choosing it changes nothing yet.
    expect(_form(tester).duration, '60');

    await tester.enterText(find.byKey(_typed), '٧٥');
    await tester.pump();
    expect(_form(tester).duration, '75');
    expect(find.text('تنتهي الساعة 19:15'), findsOneWidget);

    // A ready number on the way to another does not close the field.
    await tester.enterText(find.byKey(_typed), '30');
    await tester.pump();
    expect(find.byKey(_typed), findsOneWidget);

    await tester.enterText(find.byKey(_typed), '');
    await tester.pump();
    expect(find.byKey(const Key('planEnd')), findsNothing);
  });

  testWidgets('a stored duration outside the list opens with its own number',
      (tester) async {
    await tester.pumpWidget(const _Form(duration: '50'));
    expect(menuValue(tester, 'Duration'), 'Other');
    expect(tester.widget<TextField>(find.byKey(_typed)).controller!.text, '50');
    expect(find.text('Ends at 18:50'), findsOneWidget);
  });

  testWidgets('the start time is picked and moves the end', (tester) async {
    await tester.pumpWidget(const _Form(duration: '60'));
    await tester.tap(find.byKey(const Key('startTimeField')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AM'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Ends at 07:00'), findsOneWidget);
  });

  testWidgets('screen readers hear the name and value of the start',
      (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(const _Form(duration: '60'));
    expect(
      tester.getSemantics(find.byKey(const Key('startTimeField'))),
      isSemantics(
          label: 'Start', value: '18:00', isButton: true, hasTapAction: true),
    );
    semantics.dispose();
  });

  for (final direction in TextDirection.values) {
    testWidgets('fits a small phone with large text, $direction',
        (tester) async {
      await useSmallPhone(tester);
      final rtl = direction == TextDirection.rtl;
      await tester.pumpWidget(_Form(duration: '50', rtl: rtl, scale: 2));
      expect(tester.takeException(), isNull);
      // One under the other.
      expect(
        tester.getTopLeft(find.byKey(const Key('durationField'))).dy,
        greaterThan(
            tester.getBottomLeft(find.byKey(const Key('startTimeField'))).dy),
      );
    });

    testWidgets('start comes first in one row, $direction', (tester) async {
      await useSmallPhone(tester);
      final rtl = direction == TextDirection.rtl;
      await tester.pumpWidget(_Form(duration: '45', rtl: rtl));
      expect(tester.takeException(), isNull);
      final start = tester.getRect(find.byKey(const Key('startTimeField')));
      final duration = tester.getRect(find.byKey(const Key('durationField')));
      expect(start.top, duration.top);
      expect(start.left > duration.left, rtl);
    });
  }
}

_FormState _form(WidgetTester tester) => tester.state(find.byType(_Form));

class _Form extends StatefulWidget {
  const _Form({
    this.start = const TimeOfDay(hour: 18, minute: 0),
    required this.duration,
    this.rtl = false,
    this.scale = 1,
  });

  final TimeOfDay start;
  final String duration;
  final bool rtl;
  final double scale;

  @override
  State<_Form> createState() => _FormState();
}

class _FormState extends State<_Form> {
  late var _start = widget.start;
  late var duration = widget.duration;

  @override
  Widget build(BuildContext context) => MaterialApp(
        theme: halaqatyLightTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(widget.scale)),
          child: Directionality(
            textDirection: widget.rtl ? TextDirection.rtl : TextDirection.ltr,
            child: child!,
          ),
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: StartAndDurationFields(
              start: _start,
              duration: duration,
              onStartChanged: (start) => setState(() => _start = start),
              onDurationChanged: (text) => setState(() => duration = text),
            ),
          ),
        ),
      );
}
