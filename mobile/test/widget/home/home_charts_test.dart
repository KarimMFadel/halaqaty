import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/home/presentation/home_charts.dart';

import '../../helpers/home_test_app.dart';
import '../../helpers/small_phone.dart';

Finder _inside(String key, Finder finder) =>
    find.descendant(of: homeKey(key), matching: finder);

Color? _colorOf(DecoratedBox box) => (box.decoration as BoxDecoration).color;

/// The marks that are drawn by hand: dashed or hatched.
Finder _drawn(Finder inside) => find.descendant(
    of: inside,
    matching: find.byWidgetPredicate(
        (widget) => widget is CustomPaint && widget.painter != null));

/// How much of its height each partly filled mark has.
List<double?> _shares(WidgetTester tester, Finder inside) => tester
    .widgetList<FractionallySizedBox>(find.descendant(
        of: inside, matching: find.byType(FractionallySizedBox)))
    .map((box) => box.heightFactor)
    .toList();

/// The columns of the card with [key], without their numbers and labels.
Finder _columns(String key) => find.descendant(
    of: _inside(key, find.byType(HomeColumns)),
    matching: find.byWidgetPredicate((widget) =>
        widget is SizedBox &&
        widget.child != null &&
        widget.child is! FittedBox));

List<double?> _heights(WidgetTester tester, String key) => tester
    .widgetList<SizedBox>(_columns(key))
    .map((box) => box.height)
    .toList();

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  testWidgets('a milestone fills the recited Ayahs and dashes the rest',
      (tester) async {
    await showHome(tester, 'student-normal');
    final scheme =
        Theme.of(tester.element(homeKey('homeMilestone'))).colorScheme;
    final marks = find.byType(AyahMarks);
    final filled = tester.widgetList<DecoratedBox>(
        find.descendant(of: marks, matching: find.byType(DecoratedBox)));
    expect(filled, hasLength(38));
    expect(filled.every((mark) => _colorOf(mark) == scheme.primary), isTrue);
    expect(_drawn(marks), findsNWidgets(6));
  });

  testWidgets('a long Surah fills its bar by what was recited', (tester) async {
    await showHome(tester, 'student-normal',
        change: (answer) => homePart(answer, 'learning', 'milestone')
          ..['surah_id'] = 2
          ..['ayah_count'] = 286
          ..['covered_ayahs'] = 143);
    expect(
        tester
            .widget<LinearProgressIndicator>(
                find.byType(LinearProgressIndicator))
            .value,
        0.5);
  });

  for (final (count, isShown) in [(10, true), (26, true), (27, false)]) {
    testWidgets('$count students have a mark each: $isShown', (tester) async {
      await showHome(tester, 'staff-normal',
          change: (answer) =>
              homePart(answer, 'circles', 'readiness')['student_count'] =
                  count);
      final marks = find.byType(ReadinessMarks);
      expect(marks, isShown ? findsOneWidget : findsNothing);
      if (!isShown) return;
      expect(find.descendant(of: marks, matching: find.byType(DecoratedBox)),
          findsNWidgets(count - 2));
      expect(_drawn(marks), findsNWidgets(2));
    });
  }

  testWidgets('a person with both roles has the sentence without marks',
      (tester) async {
    await showHome(tester, 'both-normal');
    expect(homeWords(tester, 'homeSession'), contains('8 من 10 طلاب'));
    expect(find.byType(ReadinessMarks), findsNothing);
  });

  testWidgets('a session is as high as who attended, filled by who recited',
      (tester) async {
    await showHome(tester, 'staff-normal');
    expect(_heights(tester, 'homeLastSessions'), [
      for (final attended in [9, 8, 10, 9, 9, 10])
        moreOrLessEquals(42 * attended / 10),
    ]);
    expect(_shares(tester, homeKey('homeLastSessions')),
        [6 / 9, 6 / 8, 7 / 10, 5 / 9, 7 / 9, 8 / 10]);
  });

  testWidgets('revision columns compare the Surahs, and only overdue is drawn',
      (tester) async {
    await showHome(tester, 'student-normal');
    expect(_heights(tester, 'homeRevision'), [
      28,
      for (final surahs in [9, 7, 5]) moreOrLessEquals(28 * surahs / 14),
      9, // Enough to see the hatching.
    ]);
    final hatched = _drawn(homeKey('homeRevision'));
    expect(hatched, findsOneWidget);
    final overdue = _inside('homeRevision', find.text('+30'));
    expect(tester.getCenter(hatched).dx,
        moreOrLessEquals(tester.getCenter(overdue).dx, epsilon: 1));
    final scheme = Theme.of(tester.element(overdue)).colorScheme;
    expect(tester.widget<Text>(overdue).style?.color, scheme.care);
    expect(hatched, paints..line(color: scheme.care));
  });

  testWidgets('nothing overdue has no fifth column', (tester) async {
    await showHome(tester, 'student-normal',
        change: (answer) =>
            homePart(answer, 'learning', 'revision')['stale'] = 0);
    expect(_heights(tester, 'homeRevision'), hasLength(4));
    expect(_drawn(homeKey('homeRevision')), findsNothing);
  });

  for (final textScale in [1.3, 2.0]) {
    testWidgets('+30 stays on one line at $textScale, and columns stay level',
        (tester) async {
      await useSmallPhone(tester);
      useHomePhone(tester, const Size(360, 640));
      await showHome(tester, 'student-normal',
          app: (server) => HomeTestApp(server, textScale: textScale));
      final paragraph = tester.renderObject<RenderParagraph>(find.descendant(
          of: find.text('+30'), matching: find.byType(RichText)));
      expect(
          paragraph
              .getBoxesForSelection(
                  const TextSelection(baseOffset: 0, extentOffset: 3))
              .map((box) => box.top.round())
              .toSet(),
          hasLength(1));
      final bottoms = [
        for (final column in _columns('homeRevision').evaluate())
          tester.getRect(find.byWidget(column.widget)).bottom.round(),
      ];
      expect(bottoms.toSet(), hasLength(1));
    });
  }

  testWidgets("the journey fills each Juz' by its recited share",
      (tester) async {
    await showHome(tester, 'student-normal', change: (answer) {
      final juz =
          homePart(answer, 'learning', 'journey')['juz'] as List<dynamic>;
      juz[1] = 2;
    });
    final strip = find.byType(JuzStrip);
    final scheme = Theme.of(tester.element(strip)).colorScheme;
    // A started Juz' shows at least a little.
    expect(_shares(tester, strip), [0.6, 0.12, 0.35]);
    final partial = tester.widgetList<ColoredBox>(
        find.descendant(of: strip, matching: find.byType(ColoredBox)));
    expect(partial.map((box) => box.color).toSet(), {scheme.partialFill});
    final colors = tester
        .widgetList<DecoratedBox>(
            find.descendant(of: strip, matching: find.byType(DecoratedBox)))
        .map(_colorOf)
        .toList();
    expect(colors.indexOf(scheme.primary), 29);
    expect(colors.where((color) => color != null), hasLength(1));
  });

  testWidgets('a better grade is a higher stair, and the last has the colour',
      (tester) async {
    await showHome(tester, 'student-weak-grade');
    final stairs = tester
        .widgetList<Container>(_inside('homeWeakGrade', find.byType(Container)))
        .where((stair) => stair.constraints?.minHeight != null)
        .where((stair) => stair.decoration is BoxDecoration)
        .toList();
    final scheme =
        Theme.of(tester.element(homeKey('homeWeakGrade'))).colorScheme;
    expect(stairs.map((stair) => stair.constraints!.minHeight),
        [18 + 4 * 9, 18 + 3 * 9, 18 + 2 * 9]);
    expect(stairs.map((stair) => (stair.decoration! as BoxDecoration).color), [
      scheme.neutralFill,
      scheme.neutralFill,
      scheme.care,
    ]);
  });
}
