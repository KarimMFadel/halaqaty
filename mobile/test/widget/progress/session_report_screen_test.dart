import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/progress/domain/session_report.dart';
import 'package:halaqaty_mobile/features/progress/presentation/session_report_card.dart';
import 'package:halaqaty_mobile/features/progress/presentation/session_report_screen.dart';

import '../../helpers/session_summary_app.dart';
import '../../helpers/small_phone.dart';
import 'progress_test_app.dart';

void main() {
  testWidgets('shares exactly the picture on screen', (tester) async {
    final app = await _open(tester);
    await tapInPage(tester, _phrase(ReportPhrase.effort));
    await shareReport(tester);

    final (shown, sent) = (await tester.runAsync(() async => (
          await _pixels(await captureReport(_picture(tester))),
          await _pixels(app.shared.single),
        )))!;
    expect(sent, shown);
    expect(find.byKey(const Key('halaqatyErrorSnackBar')), findsNothing);
  });

  testWidgets('has the facts of the session and the open assignment',
      (tester) async {
    await _open(tester);
    expect(_card('ليلى حسن'), findsOneWidget);
    expect(_card('حلقة الفجر · الخميس 17 ديسمبر 2026'), findsOneWidget);
    expect(_card('سورة الملك، الآيات 1 إلى 15'), findsOneWidget);
    expect(_card('سورة القلم، الآيات 1 إلى 33'), findsOneWidget);
    expect(_card('سورة الملك، الآيات 16 إلى 30'), findsOneWidget);
  });

  testWidgets('a share list that does not open is said, and can be retried',
      (tester) async {
    final app = SessionSummaryApp()..canShare = false;
    await _open(tester, app: app);
    await shareReport(tester);
    expect(find.text('تعذّر فتح المشاركة. حاول مرة أخرى.'), findsOneWidget);

    app.canShare = true;
    await shareReport(tester);
    expect(app.shared, hasLength(1));
  });

  for (final rtl in [true, false]) {
    testWidgets(
        'opens in the app language, and the choice changes the report only '
        '(${rtl ? 'Arabic' : 'English'})', (tester) async {
      await _open(tester, rtl: rtl);
      await tapInPage(tester, _phrase(ReportPhrase.effort));
      await _write(tester, 'نراكم الأحد');
      expect(_card(rtl ? 'الحضور' : 'Attendance'), findsOneWidget);
      expect(_card(ReportPhrase.effort.text(rtl: rtl)), findsOneWidget);

      await tapInPage(tester,
          find.byKey(Key('reportLanguage-${rtl ? 'english' : 'arabic'}')));
      expect(_card(rtl ? 'Attendance' : 'الحضور'), findsOneWidget);
      expect(_card(ReportPhrase.effort.text(rtl: !rtl)), findsOneWidget);
      expect(_card('نراكم الأحد'), findsOneWidget);
      expect(find.text(rtl ? 'مشاركة' : 'Share'), findsOneWidget);
      expect(find.text(rtl ? 'تقرير المتابعة' : 'Follow-up report'),
          findsOneWidget);
    });
  }

  testWidgets('says who it is for, and nothing about age or permission',
      (tester) async {
    for (final rtl in [true, false]) {
      await _open(tester, rtl: rtl);
      expect(
          find.textContaining(
              rtl ? 'مع ولي أمر الطالب فقط' : "only with the student's parent"),
          findsOneWidget);
      expect(find.textContaining(RegExp('18|سنة|استئذان|permission|age ')),
          findsNothing);
    }
  });

  testWidgets('a phrase is added and removed; own words follow the phrases',
      (tester) async {
    await _open(tester);
    expect(_card('كلمة المعلم'), findsNothing);
    await _write(tester, 'نراكم الأحد');
    await tapInPage(tester, _phrase(ReportPhrase.revision));
    final phrase = _card(ReportPhrase.revision.text(rtl: true));
    expect(tester.getTopLeft(phrase).dy,
        lessThan(tester.getTopLeft(_card('نراكم الأحد')).dy));

    await tapInPage(tester, _phrase(ReportPhrase.revision));
    expect(phrase, findsNothing);
    expect(_card('كلمة المعلم'), findsOneWidget);
  });

  testWidgets('own words stop at 300 characters', (tester) async {
    await _open(tester);
    await _write(tester, 'ك' * 301);
    expect(tester.widget<TextField>(_ownWords).controller!.text,
        hasLength(maxReportWords));
  });

  testWidgets('asks once before own words are lost, and keeps nothing',
      (tester) async {
    await _open(tester);
    await _write(tester, 'نراكم الأحد');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('متابعة الكتابة'));
    await tester.pumpAndSettle();
    expect(_card('نراكم الأحد'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reportDiscard')));
    await tester.pumpAndSettle();
    expect(find.byType(SessionReportScreen), findsNothing);

    await tapInPage(tester, _layla);
    expect(_card('كلمة المعلم'), findsNothing);
    expect(tester.widget<TextField>(_ownWords).controller!.text, isEmpty);
  });

  testWidgets('shared words, or phrases alone, are left without a question',
      (tester) async {
    await _open(tester);
    await tapInPage(tester, _phrase(ReportPhrase.effort));
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(SessionReportScreen), findsNothing);

    await tapInPage(tester, _layla);
    await _write(tester, 'نراكم الأحد');
    await shareReport(tester);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(SessionReportScreen), findsNothing);
  });

  testWidgets('the picture opens large, starting where its lines start',
      (tester) async {
    await _open(tester);
    await tapInPage(tester, find.byKey(const Key('reportEnlarge')));
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(tester.getTopRight(find.byType(SessionReportCard)).dx,
        closeTo(390, 0.5));
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(find.byType(SessionReportScreen), findsOneWidget);
  });

  testWidgets('a screen reader reads the picture, one line at a time',
      (tester) async {
    final semantics = tester.ensureSemantics();
    await _open(tester, rtl: false);
    String plain(String text) => withoutIsolates(text).replaceAll('\n', ', ');
    final spoken = [
      for (final node in tester.semantics.simulatedAccessibilityTraversal())
        plain(node.label),
    ];
    expect(
        spoken,
        containsAllInOrder([
          contains('Attendance, Present'),
          'Recitation',
          contains('New memorization, Al-Mulk, Ayahs 1 to 15, Excellent'),
          contains('Near revision, Al-Qalam, Ayahs 1 to 33'),
          'Next assignment',
          contains('New memorization, Al-Mulk, Ayahs 16 to 30'),
        ]));
    semantics.dispose();
  });

  for (final rtl in [true, false]) {
    for (final brightness in Brightness.values) {
      testWidgets(
          'fits 320 dp at 200% text (${rtl ? 'rtl' : 'ltr'}, '
          '${brightness.name})', (tester) async {
        final semantics = tester.ensureSemantics();
        await useSmallPhone(tester);
        await _open(tester,
            rtl: rtl, brightness: brightness, textScale: 2, size: null);
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await tester.ensureVisible(_ownWords);
        await tester.pumpAndSettle();
        await tester.tap(_ownWords);
        await openKeyboard(tester, height: 240);
        await expectReachable(tester, _ownWords);
        await tester.ensureVisible(_phrase(ReportPhrase.focus));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        semantics.dispose();
      });
    }
  }
}

final _layla = find.byKey(const Key('sessionReport-layla'));
final _ownWords = find.byKey(const Key('reportOwnWords'));

Finder _phrase(ReportPhrase phrase) =>
    find.byKey(Key('reportPhrase-${phrase.name}'));

/// A line of the picture.
Finder _card(String text) => find.descendant(
    of: find.byType(SessionReportCard),
    matching: find.byWidgetPredicate((widget) =>
        widget is Text && withoutIsolates(widget.data ?? '') == text));

RenderRepaintBoundary _picture(WidgetTester tester) => tester.renderObject(find
    .ancestor(
        of: find.byType(SessionReportCard),
        matching: find.byType(RepaintBoundary))
    .first);

Future<Uint8List> _pixels(Uint8List png) async {
  final frame = await (await ui.instantiateImageCodec(png)).getNextFrame();
  return (await frame.image.toByteData())!.buffer.asUint8List();
}

Future<void> _write(WidgetTester tester, String words) async {
  await tester.ensureVisible(_ownWords);
  await tester.pumpAndSettle();
  await tester.enterText(_ownWords, words);
  await tester.pumpAndSettle();
}

/// Opens Layla's report from the summary.
Future<SessionSummaryApp> _open(
  WidgetTester tester, {
  SessionSummaryApp? app,
  bool rtl = true,
  Brightness brightness = Brightness.light,
  double textScale = 1,
  Size? size = const Size(390, 844),
}) async {
  final opened = app ?? SessionSummaryApp();
  await opened.pump(tester,
      rtl: rtl, brightness: brightness, textScale: textScale, size: size);
  await tapInPage(tester, _layla);
  return opened;
}
