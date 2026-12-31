import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/attendance/data/attendance_api_client.dart';
import 'package:halaqaty_mobile/features/progress/domain/next_assignment.dart';
import 'package:halaqaty_mobile/features/progress/domain/session_report.dart';
import 'package:halaqaty_mobile/features/progress/presentation/session_report_card.dart';

import '../../helpers/halaqaty_test_app.dart';
import '../../helpers/session_report_samples.dart';
import '../../helpers/small_phone.dart';

void main() {
  testWidgets('says everything in Arabic, in the approved order',
      (tester) async {
    await _show(tester, sampleReport(phrases: {ReportPhrase.effort}));

    expect(_texts(tester), [
      'ليلى حسن',
      'حلقة الفجر · الخميس 24 ديسمبر 2026',
      'الحضور',
      'حاضر',
      'التسميع',
      'حفظ جديد',
      'سورة الملك، الآيات 1 إلى 15',
      'جيد',
      'مراجعة قريبة',
      'سورة القلم، الآيات 1 إلى 33',
      'ممتاز',
      'الواجب القادم',
      'حفظ جديد',
      'سورة الملك، الآيات 16 إلى 30',
      'مراجعة قريبة',
      'سورة الملك، الآيات 1 إلى 15',
      'كلمة المعلم',
      'بارك الله في هذا الجهد.',
      'تطبيق حلقتي',
    ]);
  });

  testWidgets('says the same in English', (tester) async {
    await _show(
        tester,
        sampleReport(
            language: ReportLanguage.english, phrases: {ReportPhrase.effort}));

    expect(_texts(tester), [
      'ليلى حسن',
      'حلقة الفجر · Thursday, December 24, 2026',
      'Attendance',
      'Present',
      'Recitation',
      'New memorization',
      'Al-Mulk, Ayahs 1 to 15',
      'Good',
      'Near revision',
      'Al-Qalam, Ayahs 1 to 33',
      'Excellent',
      'Next assignment',
      'New memorization',
      'Al-Mulk, Ayahs 16 to 30',
      'Near revision',
      'Al-Mulk, Ayahs 1 to 15',
      "The teacher's word",
      'May Allah bless this effort.',
      'Halaqaty app',
    ]);
  });

  testWidgets('a section with nothing in it is not shown', (tester) async {
    await _show(
        tester,
        sampleReport(
            isAttendanceRecorded: false,
            turns: const [],
            assignment: const {}));

    expect(_texts(tester),
        ['ليلى حسن', 'حلقة الفجر · الخميس 24 ديسمبر 2026', 'تطبيق حلقتي']);
  });

  testWidgets('own words follow the phrases, and empty words add nothing',
      (tester) async {
    await _show(
        tester,
        sampleReport(
            phrases: {ReportPhrase.revision, ReportPhrase.effort},
            ownWords: ' نراكم الأحد.\n\nشكرًا. '));
    expect(_texts(tester).skipWhile((text) => text != 'كلمة المعلم'), [
      'كلمة المعلم',
      'بارك الله في هذا الجهد.',
      'المراجعة اليومية في البيت تساعد على التثبيت.',
      'نراكم الأحد.',
      'شكرًا.',
      'تطبيق حلقتي',
    ]);

    await _show(tester, sampleReport(ownWords: ' \n '));
    expect(find.text('كلمة المعلم'), findsNothing);
  });

  for (final (status, arabic, english) in [
    (AttendanceStatus.present, 'حاضر', 'Present'),
    (AttendanceStatus.late, 'متأخر', 'Late'),
    (AttendanceStatus.absent, 'غائب', 'Absent'),
    (AttendanceStatus.excused, 'بعذر', 'Excused'),
  ]) {
    testWidgets('attendance ${status.value} has no reason beside it',
        (tester) async {
      for (final language in ReportLanguage.values) {
        await _show(
            tester,
            sampleReport(
              language: language,
              attendance: sampleAttendance(status, reason: 'سفر عائلي'),
              turns: const [],
              assignment: const {},
            ));
        expect(_texts(tester).sublist(2, 4), [
          language == ReportLanguage.arabic ? 'الحضور' : 'Attendance',
          language == ReportLanguage.arabic ? arabic : english,
        ]);
        expect(find.textContaining('سفر'), findsNothing);
      }
    });
  }

  for (final (grade, arabic, english) in [
    (
      'repeat',
      'يُعاد التسميع بعد مزيد من التثبيت',
      'To be recited again after more practice'
    ),
    ('acceptable', 'مقبول', 'Acceptable'),
    ('needs_review', 'يحتاج مراجعة', 'Needs review'),
    (null, null, null),
  ]) {
    testWidgets('a turn graded $grade', (tester) async {
      for (final language in ReportLanguage.values) {
        await _show(
            tester,
            sampleReport(
              language: language,
              turns: [sampleTurn(grade: grade, notes: 'ملاحظة للطالب')],
              assignment: const {},
            ));
        final words = language == ReportLanguage.arabic ? arabic : english;
        // The heading, the kind, the range, the grade if any, the footer.
        expect(_texts(tester).sublist(7, _texts(tester).length - 1),
            [if (words != null) words]);
        expect(find.textContaining('ملاحظة للطالب'), findsNothing);
      }
    });
  }

  testWidgets('ranges of one Ayah, and across Surahs', (tester) async {
    final turns = [
      sampleTurn(arabic: 'البقرة', english: 'Al-Baqarah', from: 255, to: 255),
      sampleTurn(
          arabic: 'النبأ',
          english: 'An-Naba',
          endArabic: 'الناس',
          endEnglish: 'An-Nas',
          to: 6),
    ];
    final assignment = {
      AssignmentPart.farRevision: samplePart(78, 30, 20, toSurahId: 79),
    };
    await _show(tester, sampleReport(turns: turns, assignment: assignment));
    for (final range in [
      'سورة البقرة، الآية 255',
      'من سورة النبأ، الآية 1، إلى سورة الناس، الآية 6',
      'من سورة النبأ، الآية 30، إلى سورة النازعات، الآية 20',
    ]) {
      expect(_texts(tester), contains(range));
    }
    await _show(
        tester,
        sampleReport(
            language: ReportLanguage.english,
            turns: turns,
            assignment: assignment));
    expect(_texts(tester), contains('Al-Baqarah, Ayah 255'));
    expect(_texts(tester), contains('From An-Naba, Ayah 1, to An-Nas, Ayah 6'));
  });

  testWidgets('the assignment is the whole part, not the suggested rest',
      (tester) async {
    await _show(
        tester,
        sampleReport(turns: const [], assignment: {
          AssignmentPart.newMemorization: samplePart(67, 1, 15, restFrom: 9),
        }));
    expect(_texts(tester), contains('سورة الملك، الآيات 1 إلى 15'));
    expect(find.textContaining('9'), findsNothing);
  });

  testWidgets('a person who gave no name is named in the report language',
      (tester) async {
    await _show(tester, sampleReport(name: 'Member'));
    expect(_texts(tester).first, 'عضو');
  });

  testWidgets('the picture ignores dark mode, bold text, and text size',
      (tester) async {
    await useSmallPhone(tester);
    final plain = await _draw(tester, sampleReport());
    final changed = await _draw(tester, sampleReport(),
        brightness: Brightness.dark,
        media: (data) => data.copyWith(
            textScaler: const TextScaler.linear(2), boldText: true));
    expect(plain.width, 900);
    expect(changed.size, plain.size);
    expect(changed.pixels, plain.pixels);
  });

  for (final language in ReportLanguage.values) {
    testWidgets('nothing is cut however long it is (${language.name})',
        (tester) async {
      await useSmallPhone(tester);
      final turn = sampleTurn(
          grade: 'needs_review',
          arabic: 'المرسلات',
          english: 'Al-Mursalat',
          endArabic: 'المطففين',
          endEnglish: 'Al-Mutaffifin',
          to: 36);
      final picture = await _draw(
          tester,
          sampleReport(
            language: language,
            name: 'عبد الرحمن بن محمد بن عبد العزيز الأنصاري القحطاني',
            turns: [for (var i = 0; i < 30; i++) turn],
            phrases: ReportPhrase.values.toSet(),
            ownWords: 'كلمة طويلة ' * 27,
          ));

      expect(tester.takeException(), isNull);
      expect(picture.height, lessThanOrEqualTo(4096));
      expect(picture.width, greaterThan(450), reason: 'still sharp enough');
      for (final paragraph
          in tester.renderObjectList<RenderParagraph>(find.byType(RichText))) {
        expect(paragraph.didExceedMaxLines, isFalse);
        expect(paragraph.maxLines, isNull);
      }
      // The corners are painted, so no app shows them black.
      expect(picture.pixels[3], 255);
      expect(picture.pixels.last, 255);
    });
  }
}

GlobalKey _boundary = GlobalKey();

Future<void> _show(WidgetTester tester, SessionReport report,
        {Brightness? brightness,
        MediaQueryData Function(MediaQueryData)? media}) =>
    tester.pumpWidget(HalaqatyTestApp(
      brightness: brightness,
      builder: (context, child) => MediaQuery(
          data: (media ?? (data) => data)(MediaQuery.of(context)),
          child: child!),
      home: SingleChildScrollView(
        child: FittedBox(
          child:
              RepaintBoundary(key: _boundary, child: SessionReportCard(report)),
        ),
      ),
    ));

typedef _Picture = ({int width, int height, Size size, Uint8List pixels});

/// Decodes the PNG that would be shared.
Future<_Picture> _draw(WidgetTester tester, SessionReport report,
    {Brightness? brightness,
    MediaQueryData Function(MediaQueryData)? media}) async {
  await _show(tester, report, brightness: brightness, media: media);
  await tester.pumpAndSettle();
  final boundary =
      _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  return (await tester.runAsync(() async {
    final png = await captureReport(boundary);
    if (Platform.environment['REPORT_PICTURE'] case final folder?) {
      File('$folder/${report.language.name}-${report.student.turns.length}.png')
          .writeAsBytesSync(png);
    }
    final image =
        (await (await ui.instantiateImageCodec(png)).getNextFrame()).image;
    final pixels = await image.toByteData();
    return (
      width: image.width,
      height: image.height,
      size: Size(image.width.toDouble(), image.height.toDouble()),
      pixels: pixels!.buffer.asUint8List(),
    );
  }))!;
}

/// What the picture says, from top to bottom, without direction marks.
List<String> _texts(WidgetTester tester) => [
      for (final text in tester.widgetList<Text>(find.byType(Text)))
        text.data!.replaceAll(RegExp('[\u2066-\u2069\u2060]'), ''),
    ];
