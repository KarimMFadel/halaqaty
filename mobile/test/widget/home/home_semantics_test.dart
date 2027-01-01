import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/home_server.dart';
import '../../helpers/home_test_app.dart';

/// What a screen reader says on the page of Home, in its order. A button has a
/// star.
List<String> _heard(WidgetTester tester) => [
      for (final node in tester.semantics.simulatedAccessibilityTraversal())
        if (_read(node) case final words? when words.isNotEmpty) words,
    ];

String? _read(SemanticsNode node) {
  final data = node.getSemanticsData();
  final words = plainHomeWords(data.label).trim();
  if (words.isEmpty) return null;
  return data.flagsCollection.isButton ? '* $words' : words;
}

/// Expects the parts that start with [starts] one after the other, with no
/// other part between them.
void _expectOrder(List<String> heard, List<String> starts) {
  final first = heard.indexWhere((part) => part.startsWith(starts.first));
  expect(first, isNonNegative, reason: '$heard');
  final parts = heard.skip(first).take(starts.length).toList();
  expect(parts, [for (final start in starts) startsWith(start)]);
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  for (final rtl in [true, false]) {
    String text(String ar, String en) => rtl ? ar : en;
    final language = text('Arabic', 'English');

    Future<List<String>> hear(WidgetTester tester, String example) async {
      await showHome(tester, example,
          app: (server) => HomeTestApp(server, rtl: rtl));
      return _heard(tester);
    }

    testWidgets(
        'staff hear the session, then what waits, then the tiles, $language',
        (tester) async {
      final semantics = tester.ensureSemantics();
      final heard = await hear(tester, 'staff-normal');
      _expectOrder(heard, [
        text('بعد  ساعتين', 'In  2  hours'),
        text('* حدّد الواجب', '* Set assignments'),
        text('بانتظارك في كل حلقاتك', 'Waiting for you'),
        '* 2',
        '* 1',
        '* 2',
        text('* حلقة النور', '* حلقة النور'),
        text('* من يحتاج إليك', '* Who needs you'),
      ]);
      final session =
          heard.firstWhere((part) => part.startsWith(text('بعد', 'In')));
      expect(
          session, contains(text('8 من 10 طلاب لهم واجب', '8 of 10 students')));
      expect(session, isNot(contains(text('بانتظارك', 'Waiting'))));
      semantics.dispose();
    });

    testWidgets('a person with both roles hears the switch first, $language',
        (tester) async {
      final semantics = tester.ensureSemantics();
      _expectOrder(await hear(tester, 'both-normal'), [
        text('عرض الرئيسية', 'Home view'),
        text('* حفظي', '* My learning'),
        text('* حلقاتي', '* My circles'),
        text('بعد  ساعتين', 'In  2  hours'),
      ]);
      semantics.dispose();
    });

    testWidgets(
        'a new account hears the ways to begin, then the journey, $language',
        (tester) async {
      final semantics = tester.ensureSemantics();
      _expectOrder(await hear(tester, 'new-account'), [
        text('* اكتشاف حلقة', '* Discover a circle'),
        text('* لديّ رابط دعوة', '* I have an invite link'),
        text('* إنشاء حلقة', '* Create a circle'),
        text('رحلتك في القرآن', 'Your journey'),
      ]);
      semantics.dispose();
    });

    testWidgets('nothing waiting is a part of its own, $language',
        (tester) async {
      final semantics = tester.ensureSemantics();
      _expectOrder(await hear(tester, 'staff-quiet'), [
        text('بعد  يومين', 'In  2  days'),
        text('بانتظارك في كل حلقاتك', 'Waiting for you'),
        '* حلقة النور',
        text('* خبر جيد', '* Good news'),
      ]);
      semantics.dispose();
    });
  }

  testWidgets('loading is a part of its own, and is announced', (tester) async {
    final semantics = tester.ensureSemantics();
    final server = HomeServer(null)..hold();
    await tester.pumpWidget(HomeTestApp(server, rtl: false).widget());
    await tester.pump(const Duration(milliseconds: 300));
    final loading = tester.getSemantics(homeKey('homeLoading'));
    expect(loading.label, 'Loading');
    expect(loading.flagsCollection.isLiveRegion, isTrue);
    server.release();
    await tester.pumpAndSettle();
    semantics.dispose();
  });

  testWidgets('a screen reader announces that Home may be out of date',
      (tester) async {
    final semantics = tester.ensureSemantics();
    final server = await showHome(tester, 'student-normal', app: englishHome);
    server.answer = null;
    await tester.fling(homeKey('homeSession'), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    final outdated = tester.getSemantics(homeKey('homeOutdated'));
    expect(outdated.label, 'This may be out of date');
    expect(outdated.flagsCollection.isLiveRegion, isTrue);
    semantics.dispose();
  });

  testWidgets('the switch says which side is open and that the other is live',
      (tester) async {
    final semantics = tester.ensureSemantics();
    await showHome(tester, 'both-normal',
        app: englishHome,
        change: (answer) => (answer['learning'] as HomeJson)['session'] = {
              ...homePart(homeExample('student-live'), 'learning', 'session')
            });
    void expectSelected({required String open, required String other}) {
      final selected =
          tester.getSemantics(homeKey('homeSide-$open')).getSemanticsData();
      final hidden =
          tester.getSemantics(homeKey('homeSide-$other')).getSemanticsData();
      expect(selected.flagsCollection.isSelected, Tristate.isTrue);
      expect(hidden.flagsCollection.isSelected, Tristate.isFalse);
      expect(selected.flagsCollection.isButton, isTrue);
    }

    expectSelected(open: 'circles', other: 'learning');
    expect(tester.getSemantics(homeKey('homeSide-learning')).label,
        'My learning\nNow');
    await tapHome(tester, 'homeSide-learning');
    expectSelected(open: 'learning', other: 'circles');
    expect(
        tester.getSemantics(homeKey('homeSide-learning')).label, 'My learning');
    await tester.pumpWidget(const SizedBox());
    semantics.dispose();
  });
}
