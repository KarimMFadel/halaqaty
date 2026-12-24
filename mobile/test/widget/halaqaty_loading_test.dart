import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/core/design/logo_pen.dart';

const _loading = HalaqatyLoading(
    words: (ar: 'جارٍ تحميل الحلقة...', en: 'Loading the circle...'));

Widget _wait(String key) =>
    HalaqatyLoading(key: Key(key), words: _loading.words);

Widget _app(Widget child,
        {bool still = false, bool rtl = false, double textScale = 1}) =>
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
            disableAnimations: still, textScaler: TextScaler.linear(textScale)),
        child: Directionality(
          textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
          child: Scaffold(body: child),
        ),
      ),
    );

LogoPenPainter _painter(WidgetTester tester) => tester
    .widget<CustomPaint>(find.descendant(
        of: find.byType(LogoPen), matching: find.byType(CustomPaint)))
    .painter! as LogoPenPainter;

void main() {
  setUp(LogoPen.forgetLastWait);

  testWidgets('a short wait shows nothing, then only the pale logo',
      (tester) async {
    await tester.pumpWidget(_app(_loading));
    expect(find.byType(LogoPen), findsNothing);
    expect(find.text('Loading the circle...').hitTestable(), findsNothing);

    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(LogoPen), findsOneWidget);
    expect(find.text('Loading the circle...').hitTestable(), findsNothing);
    expect(_painter(tester).time.value, lessThan(Duration.zero));

    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Loading the circle...').hitTestable(), findsOneWidget);
    expect(_painter(tester).time.value, greaterThanOrEqualTo(Duration.zero));
  });

  testWidgets('words are announced when they appear and when they change',
      (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(_app(_loading));
    expect(find.bySemanticsLabel('Loading the circle...'), findsNothing);

    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.getSemantics(find.text('Loading the circle...')),
        isSemantics(isLiveRegion: true, label: 'Loading the circle...'));

    await tester.pump(const Duration(milliseconds: 4400));
    expect(
        tester.getSemantics(find.text('This is taking longer than usual...')),
        isSemantics(isLiveRegion: true));
    semantics.dispose();
  });

  testWidgets('words are in Arabic for an Arabic reader', (tester) async {
    await tester.pumpWidget(_app(_loading, rtl: true));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('جارٍ تحميل الحلقة...'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    expect(
        find.text('يستغرق التحميل وقتًا أطول من المعتاد...'), findsOneWidget);
  });

  testWidgets('a long wait offers a way back to the page before it',
      (tester) async {
    await tester.pumpWidget(_app(Builder(
      builder: (context) => TextButton(
        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: _loading))),
        child: const Text('open'),
      ),
    )));
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 14));
    expect(find.byKey(const Key('loadingGoBack')), findsNothing);

    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Still trying. You can wait or go back.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('loadingGoBack')));
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
    expect(find.byType(HalaqatyLoading), findsNothing);
  });

  testWidgets('a long wait with nowhere to go offers no way back',
      (tester) async {
    await tester.pumpWidget(_app(_loading));
    await tester.pump(const Duration(seconds: 16));
    expect(find.byKey(const Key('loadingGoBack')), findsNothing);
    expect(find.text('This is taking longer than usual...'), findsOneWidget);
  });

  testWidgets('a wait right after another shows the complete logo at once',
      (tester) async {
    await tester.pumpWidget(_app(_wait('first')));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 400));

    await tester.pumpWidget(_app(_wait('second')));
    expect(_painter(tester).time.value, logoDrawingTime);
    expect(find.text('Loading the circle...').hitTestable(), findsOneWidget);
  });

  testWidgets('a wait after a pause is drawn again', (tester) async {
    await tester.pumpWidget(_app(_wait('first')));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpWidget(_app(const SizedBox()));
    await tester.pump(const Duration(seconds: 3));

    await tester.pumpWidget(_app(_wait('second')));
    expect(find.byType(LogoPen), findsNothing);
  });

  testWidgets('without animations a wait right after another also continues',
      (tester) async {
    await tester.pumpWidget(_app(_wait('first'), still: true));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpWidget(_app(_wait('second'), still: true));
    expect(find.byType(LogoPen), findsOneWidget);
  });

  testWidgets('stopping animations for a moment does not draw the logo twice',
      (tester) async {
    await tester.pumpWidget(_app(_loading));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 500));
    expect(_painter(tester).time.value, lessThan(logoDrawingTime));

    await tester.pumpWidget(_app(_loading, still: true));
    await tester.pumpWidget(_app(_loading));
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pump(const Duration(milliseconds: 20));
    expect(_painter(tester).time.value, greaterThanOrEqualTo(logoDrawingTime));
  });

  testWidgets('the finished logo is kept as one picture', (tester) async {
    await tester.pumpWidget(_app(_loading));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 300));
    expect(_painter(tester).finished, isNull);

    await tester.runAsync(() async {
      await tester.pump(const Duration(milliseconds: 1500));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
    expect(_painter(tester).finished, isNotNull);
  });

  testWidgets('without animations the logo is complete and still',
      (tester) async {
    await tester.pumpWidget(_app(_loading, still: true));
    await tester.pump(const Duration(milliseconds: 600));
    expect(_painter(tester).isStill, isTrue);
    expect(find.text('Loading the circle...').hitTestable(), findsOneWidget);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a rebuild does not start the drawing again', (tester) async {
    await tester.pumpWidget(_app(_loading));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 900));
    final before = _painter(tester).time.value;
    await tester.pumpWidget(_app(_loading, textScale: 1.5));
    await tester.pump(const Duration(milliseconds: 100));
    expect(_painter(tester).time.value, greaterThan(before));
  });

  testWidgets('large text fits a small space', (tester) async {
    await tester.pumpWidget(_app(
        const Center(child: SizedBox(width: 280, height: 160, child: _loading)),
        textScale: 2));
    await tester.pump(const Duration(seconds: 6));
    expect(tester.takeException(), isNull);
  });
}
