import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'progress_test_app.dart';

const _divisions = '/students/me/progress/divisions';

Finder _level(String name) => find.byKey(Key('mapDivision-$name'));
Finder _row(int number) => find.byKey(Key('division-$number'));
Finder _in(int number, String text) =>
    find.descendant(of: _row(number), matching: visibleText(text));
final _search = find.byKey(const Key('divisionSearch'));

Future<void> _openTab(WidgetTester tester, String name) async {
  await tester.tap(find.byKey(Key('progressTab-$name')));
  await tester.pumpAndSettle();
}

Future<void> _choose(WidgetTester tester, String level) async {
  await tester.ensureVisible(_level(level));
  await tester.pumpAndSettle();
  await tester.tap(_level(level));
  await tester.pumpAndSettle();
}

Future<void> _openMap(WidgetTester tester, FakeProgressServer server,
    {bool rtl = true}) async {
  await pumpProgress(tester, server, rtl: rtl);
  await _openTab(tester, 'map');
}

void main() {
  testWidgets("lists each Juz with its name and the server's coverage",
      (tester) async {
    final server = FakeProgressServer()..coveredInDivision = {1: 50, 2: 199};
    await _openMap(tester, server);
    expect(find.byKey(const Key('surahTile-1')), findsOneWidget);
    expect(server.requestsTo(_divisions), isEmpty);

    await _choose(tester, 'juz');

    expect(
        server.requestsTo(_divisions).single.queryParameters, {'level': 'juz'});
    expect(_in(1, 'جزء 1، الفاتحة'), findsOneWidget);
    expect(_in(1, '50 من 200 آية، 25%'), findsOneWidget);
    expect(_in(2, '199 من 200 آية، 99%'), findsOneWidget);
    expect(find.byKey(const Key('surahTile-1')), findsNothing);
    expect(visibleText('·'), findsNothing,
        reason: 'a middle dot reads as an Arabic zero');
  });

  testWidgets('a row speaks as one text and offers no action', (tester) async {
    final semantics = tester.ensureSemantics();
    await _openMap(tester, FakeProgressServer()..coveredInDivision = {1: 50},
        rtl: false);
    await _choose(tester, 'juz');

    expect(
      tester.getSemantics(_row(1)),
      isSemantics(
        label: 'Juz 1 · \u2068الفاتحة\u2069\n50 of 200 Ayahs · 25%',
        isButton: false,
        hasTapAction: false,
      ),
    );
    expect(tester.getSemantics(_level('juz')),
        isSemantics(isSelected: true, isInMutuallyExclusiveGroup: true));
    semantics.dispose();
  });

  for (final (level, name, count) in [
    ('hizb', 'حزب', 60),
    ('rub', 'ربع', 240)
  ]) {
    testWidgets('builds the $count rows of $level lazily', (tester) async {
      final server = FakeProgressServer();
      await _openMap(tester, server);
      await _choose(tester, level);

      expect(
          server.requestsTo(_divisions).single.queryParameters['level'], level);
      expect(find.text('$name 1'), findsOneWidget);
      expect(_row(count), findsNothing);
      await scrollProgressTo(tester, _row(count));
      expect(find.text('$name $count'), findsOneWidget);
    });
  }

  testWidgets('searches by number, and a new division starts unfiltered',
      (tester) async {
    await _openMap(tester, FakeProgressServer());
    await _choose(tester, 'juz');
    await tester.enterText(_search, '٣٠');
    await tester.pumpAndSettle();
    expect(_row(30), findsOneWidget);
    expect(_row(1), findsNothing);

    await _choose(tester, 'hizb');
    expect(tester.widget<TextField>(_search).controller!.text, isEmpty);
    expect(_row(1), findsOneWidget);

    await tester.enterText(_search, '99');
    await tester.pumpAndSettle();
    await tester.tap(find.text('مسح البحث'));
    await tester.pumpAndSettle();
    expect(_row(1), findsOneWidget);
  });

  testWidgets('the division survives a change of tab and of circle',
      (tester) async {
    final server = FakeProgressServer();
    await _openMap(tester, server);
    await _choose(tester, 'hizb');
    await _openTab(tester, 'recitations');
    await _openTab(tester, 'map');
    expect(find.text('حزب 1'), findsOneWidget);
    expect(server.requestsTo(_divisions), hasLength(1));

    await tester.tap(find.byKey(const Key('progressCircleFilter')));
    await tester.pumpAndSettle();
    await tester.tap(visibleText('حلقة الفجر').last);
    await tester.pumpAndSettle();

    expect(find.text('حزب 1'), findsOneWidget);
    expect(server.requestsTo(_divisions).last.queryParameters,
        {'level': 'hizb', 'circle_id': 'fajr'});
  });

  testWidgets('divisions that fail to load leave the Surah map working',
      (tester) async {
    var works = false;
    final server = FakeProgressServer();
    server.onRequest =
        (request) => request.path == _divisions && !works ? 500 : null;
    await _openMap(tester, server);
    await _choose(tester, 'juz');
    expect(find.text('تعذر تحميل البيانات'), findsOneWidget);

    await _choose(tester, 'surah');
    expect(find.byKey(const Key('surahTile-1')), findsOneWidget);

    await _choose(tester, 'juz');
    works = true;
    await tester.tap(find.byKey(const Key('progressRetry')));
    await tester.pumpAndSettle();
    expect(_row(1), findsOneWidget);
  });

  testWidgets('a server without division boundaries yet counts as a failure',
      (tester) async {
    var hasBoundaries = false;
    final server = FakeProgressServer();
    server.onRequest = (request) => request.path == _divisions && !hasBoundaries
        ? <String, dynamic>{'level': 'juz', 'data': <Object>[]}
        : null;
    await _openMap(tester, server);
    await _choose(tester, 'juz');
    expect(find.text('تعذر تحميل البيانات'), findsOneWidget);

    await _choose(tester, 'surah');
    expect(find.byKey(const Key('surahTile-1')), findsOneWidget);

    await _choose(tester, 'juz');
    hasBoundaries = true;
    await tester.tap(find.byKey(const Key('progressRetry')));
    await tester.pumpAndSettle();
    expect(_row(1), findsOneWidget);
  });

  testWidgets('a teacher sees divisions of the chosen scope', (tester) async {
    final server = FakeProgressServer()..canAssess = true;
    await pumpProgress(tester, server, location: '/circle');
    await tester.tap(visibleText('أحمد محمد'));
    await tester.pumpAndSettle();
    await _openTab(tester, 'map');
    expect(visibleText('لتقييم حفظها'), findsOneWidget);

    await _choose(tester, 'rub');
    expect(visibleText('لتقييم حفظها'), findsNothing,
        reason: 'a division cannot be assessed');
    await tester.tap(find.byKey(const Key('progressScope-all')));
    await tester.pumpAndSettle();

    expect(find.text('ربع 1'), findsOneWidget);
    expect(
        server
            .requestsTo('/circles/fajr/progress/ahmad/divisions')
            .map((request) => request.queryParameters),
        [
          {'level': 'rub'},
          {'level': 'rub', 'scope': 'all'},
        ]);
  });

  for (final rtl in [true, false]) {
    testWidgets('fits a small phone at 200% text (rtl: $rtl)', (tester) async {
      await pumpProgress(tester, FakeProgressServer(),
          rtl: rtl, textScale: 2, size: const Size(320, 640));
      await tester.ensureVisible(find.byKey(const Key('progressTab-map')));
      await _openTab(tester, 'map');
      for (final level in ['juz', 'hizb', 'rub', 'surah']) {
        await _choose(tester, level);
        expect(tester.takeException(), isNull);
        expect(tester.getSize(_level(level)).height, greaterThanOrEqualTo(48));
      }
      await _choose(tester, 'juz');
      await scrollProgressTo(tester, _row(30));
      expect(tester.takeException(), isNull);
    });
  }
}
