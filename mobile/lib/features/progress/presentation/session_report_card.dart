import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:halaqaty_mobile/core/deleted_user.dart';
import 'package:halaqaty_mobile/core/design/logo_pen.dart';
import 'package:halaqaty_mobile/core/localized_dates.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/attendance/data/attendance_api_client.dart';
import 'package:halaqaty_mobile/features/progress/domain/next_assignment.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_models.dart';
import 'package:halaqaty_mobile/features/progress/domain/session_report.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/scheduling/application/calendar_controller.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

/// Width of the picture, in its own units.
const reportWidth = 450.0;

/// The tallest picture that every supported phone can draw, in pixels.
const _maxPictureHeight = 4096.0;

/// Draws what [boundary] shows as a PNG, whatever size it has on the screen.
Future<Uint8List> captureReport(RenderRepaintBoundary boundary) async {
  final layer = await boundary.toImage(
      pixelRatio: min(2, _maxPictureHeight / boundary.size.height));
  // A height that is not a whole number of pixels leaves a see-through last
  // row, which other apps may show as a black line.
  final recorder = ui.PictureRecorder();
  Canvas(recorder)
    ..drawColor(HalaqatyColors.backgroundLight, BlendMode.src)
    ..drawImage(layer, Offset.zero, Paint());
  final recording = recorder.endRecording();
  final picture = await recording.toImage(layer.width, layer.height);
  try {
    final png = await picture.toByteData(format: ui.ImageByteFormat.png);
    return png!.buffer.asUint8List();
  } finally {
    layer.dispose();
    recording.dispose();
    picture.dispose();
  }
}

/// The picture a parent receives. It looks the same on every phone: always
/// light, and never affected by text size or bold text. Nothing is cut; the
/// picture grows in height.
class SessionReportCard extends StatelessWidget {
  const SessionReportCard(this.report, {super.key});

  final SessionReport report;

  static final _theme = halaqatyLightTheme();
  static const _text = TextStyle(
    fontFamily: 'Cairo',
    fontSize: 17,
    height: 1.6,
    color: HalaqatyColors.onSurfaceLight,
  );

  @override
  Widget build(BuildContext context) {
    final labels = ProgressLabels(rtl: report.rtl, timezone: report.timezone);
    final attendance = report.student.attendance?.status;
    final note = report.note;
    return MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.noScaling, boldText: false),
      child: Theme(
        data: _theme,
        child: Semantics(
          container: true,
          explicitChildNodes: true,
          localeForSubtree: Locale(report.rtl ? 'ar' : 'en'),
          child: Directionality(
            textDirection: report.rtl ? TextDirection.rtl : TextDirection.ltr,
            child: DefaultTextStyle(
              style: _text,
              child: Container(
                width: reportWidth,
                color: HalaqatyColors.backgroundLight,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Header(report: report, labels: labels),
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 12,
                        children: [
                          if (attendance != null &&
                              attendance != AttendanceStatus.unknown)
                            _Section(
                              title: labels.text('الحضور', 'Attendance'),
                              beside: _Chip(
                                labels.attendanceStatus(attendance).label,
                                isGold: attendance == AttendanceStatus.late ||
                                    attendance == AttendanceStatus.absent,
                              ),
                            ),
                          if (report.student.turns.isNotEmpty)
                            _Section(
                              title: labels.text('التسميع', 'Recitation'),
                              rows: [
                                for (final turn in report.student.turns)
                                  _turn(turn, labels),
                              ],
                            ),
                          if (report.assignment.isNotEmpty)
                            _Section(
                              title: labels.text(
                                  'الواجب القادم', 'Next assignment'),
                              rows: [
                                for (final MapEntry(key: part, value: open)
                                    in report.assignment.entries)
                                  _assignment(part, open, labels),
                              ],
                            ),
                          if (note.isNotEmpty)
                            _Section.note(
                              title: labels.text(
                                  'كلمة المعلم', "The teacher's word"),
                              lines: note,
                            ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                      child: Text(
                        labels.text('تطبيق حلقتي', 'Halaqaty app'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontSize: 14, color: HalaqatyColors.neutralLight),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static _Row _turn(Recitation turn, ProgressLabels labels) => _Row(
        kind: SessionUiLabels.roundTypeLabel(turn.type, labels.rtl),
        range: reportRangeText(
          rtl: labels.rtl,
          surah:
              labels.text(turn.surahNameArabic, turn.surahNameTransliterated),
          fromAyah: turn.fromAyah,
          endSurah: labels.rtl
              ? turn.toSurahNameArabic
              : turn.toSurahNameTransliterated,
          toAyah: turn.toAyah,
        ),
        grade: turn.grade,
        labels: labels,
      );

  static _Row _assignment(
      AssignmentPart part, OpenPart open, ProgressLabels labels) {
    // The whole part, as the student sees it, not the suggested rest.
    final range = open.range;
    return _Row(
      kind: labels.assignmentPart(part),
      range: reportRangeText(
        rtl: labels.rtl,
        surah: surahName(range.surahId, rtl: labels.rtl),
        fromAyah: range.fromAyah,
        endSurah: range.toSurahId == range.surahId
            ? null
            : surahName(range.toSurahId, rtl: labels.rtl),
        toAyah: range.toAyah,
      ),
      labels: labels,
    );
  }
}

/// A range in words, for a reader who does not know the app's short form.
String reportRangeText({
  required bool rtl,
  required String surah,
  required int fromAyah,
  required String? endSurah,
  required int toAyah,
}) {
  final start = unbrokenSurah(surah);
  if (endSurah != null) {
    final end = unbrokenSurah(endSurah);
    return rtl
        ? 'من سورة $start، الآية $fromAyah، إلى سورة $end، الآية $toAyah'
        : 'From $start, Ayah $fromAyah, to $end, Ayah $toAyah';
  }
  if (fromAyah == toAyah) {
    return rtl ? 'سورة $start، الآية $fromAyah' : '$start, Ayah $fromAyah';
  }
  return rtl
      ? 'سورة $start، الآيات $fromAyah إلى $toAyah'
      : '$start, Ayahs $fromAyah to $toAyah';
}

class _Header extends StatelessWidget {
  const _Header({required this.report, required this.labels});

  final SessionReport report;
  final ProgressLabels labels;

  @override
  Widget build(BuildContext context) {
    final facts = [
      if (report.circleName case final name?) isolatedName(name),
      if (report.startedAt case final startedAt?) _day(startedAt),
    ];
    return Container(
      color: HalaqatyColors.primary,
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: Colors.white),
        child: Row(
          spacing: 14,
          children: [
            Container(
              width: 52,
              height: 52,
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
              ),
              // Drawn at once; the SVG logo loads later and could be missing.
              child: CustomPaint(
                painter: LogoPenPainter(
                  time: const AlwaysStoppedAnimation(Duration.zero),
                  colors: LogoPenColors.page(SessionReportCard._theme),
                  isStill: true,
                ),
              ),
            ),
            Expanded(
              child: MergeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      isolatedName(localizedPersonName(report.student.name,
                          rtl: report.rtl)),
                      style: const TextStyle(
                          fontSize: 23,
                          height: 1.35,
                          fontWeight: FontWeight.w700),
                    ),
                    if (facts.isNotEmpty)
                      Text(facts.join(' · '),
                          style: const TextStyle(fontSize: 15)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _day(DateTime instant) {
    final day = calendarTimeInZone(instant, report.timezone);
    return '${localizedWeekday(day.weekday, report.rtl)}'
        '${report.rtl ? '' : ','} ${labels.date(instant)}';
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, this.beside, this.rows = const []})
      : lines = const [];

  const _Section.note({required this.title, required this.lines})
      : beside = null,
        rows = const [];

  final String title;
  final Widget? beside;
  final List<_Row> rows;

  /// The teacher's word, shown on gold.
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final heading = Semantics(
      header: true,
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: HalaqatyColors.primary,
        ),
      ),
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: lines.isEmpty ? Colors.white : const Color(0xFFFBF3E7),
        border: Border.all(
            color: lines.isEmpty
                ? const Color(0xFFDCD9E0)
                : HalaqatyColors.secondaryLight),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (beside case final beside?)
            MergeSemantics(
              child: Row(children: [Expanded(child: heading), beside]),
            )
          else
            heading,
          for (final (index, row) in rows.indexed) ...[
            if (index > 0)
              const Divider(height: 1, thickness: 1, color: Color(0xFFE6E3EA)),
            Padding(
              padding: EdgeInsets.only(
                  top: 9, bottom: index == rows.length - 1 ? 0 : 9),
              child: row,
            ),
          ],
          for (final line in lines) Text(isolatedName(line)),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.kind,
    required this.range,
    required this.labels,
    this.grade,
  });

  final String kind;
  final String range;
  final String? grade;
  final ProgressLabels labels;

  @override
  Widget build(BuildContext context) {
    final grade = this.grade;
    // A sentence instead of the one word that sounds harsh to a parent.
    final isRepeat = grade == 'repeat';
    return MergeSemantics(
      child: Row(
        spacing: 12,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(kind, style: const TextStyle(fontWeight: FontWeight.w700)),
                Text(range,
                    style: const TextStyle(
                        fontSize: 15, color: Color(0xFF555555))),
                if (isRepeat)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: _Chip(
                      labels.text('يُعاد التسميع بعد مزيد من التثبيت',
                          'To be recited again after more practice'),
                      isGold: true,
                    ),
                  ),
              ],
            ),
          ),
          if (grade != null && !isRepeat)
            _Chip(SessionUiLabels.gradeLabel(grade, labels.rtl)),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.label, {this.isGold = false});

  final String label;
  final bool isGold;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
        decoration: BoxDecoration(
          color: isGold
              ? HalaqatyColors.secondaryLight
              : HalaqatyColors.softGreenLight,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: isGold
                ? HalaqatyColors.onSecondaryContainerLight
                : HalaqatyColors.primaryDark,
          ),
        ),
      );
}
