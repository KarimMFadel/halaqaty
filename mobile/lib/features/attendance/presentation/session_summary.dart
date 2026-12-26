import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/core/deleted_user.dart';
import 'package:halaqaty_mobile/features/attendance/data/attendance_api_client.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_models.dart';
import 'package:halaqaty_mobile/features/progress/domain/session_summary.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

/// Who recited, then who did not, then people whose account was deleted and
/// about whom nobody can say. No order or count depends on a grade.
List<Widget> sessionSummaryGroups({
  required SessionSummary summary,
  required ProgressLabels labels,
  required Widget Function(SessionStudent student) student,
  required Widget Function(AttendanceRecord record, int index) deleted,
}) {
  final (:recited, :notRecited, deleted: records) = summary;
  final count = recited.length;
  final total = count + notRecited.length;
  return [
    if (total > 0)
      _GroupHeading(
        count == 0
            ? labels.text(
                'لم يسمّع أحد في هذه الجلسة', 'Nobody recited in this session')
            : labels.text(
                'سمّعوا: $count من $total', 'Recited: $count of $total'),
        key: const Key('summaryCount'),
      ),
    ...recited.map(student),
    if (count > 0 && notRecited.isNotEmpty)
      _GroupHeading(labels.text(
          'لم يسمّعوا في هذه الجلسة', 'Did not recite in this session')),
    ...notRecited.map(student),
    if (records.isNotEmpty)
      _GroupHeading(labels.text('حسابات محذوفة', 'Deleted accounts')),
    for (final (index, record) in records.indexed) deleted(record, index),
  ];
}

class _GroupHeading extends StatelessWidget {
  const _GroupHeading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 8),
        child: Semantics(
          header: true,
          child: Text(text, style: Theme.of(context).textTheme.titleMedium),
        ),
      );
}

/// One student of the session: attendance, every completed turn, and what
/// staff can do about them.
class SessionStudentCard extends StatelessWidget {
  const SessionStudentCard({
    required super.key,
    required this.student,
    required this.labels,
    required this.isReportShared,
    this.correction,
    this.correctButton,
    this.report,
  });

  final SessionStudent student;
  final ProgressLabels labels;

  /// Whether the share list was opened with this student's report.
  final bool isReportShared;

  /// Why the attendance was corrected, if it was.
  final String? correction;
  final Widget? correctButton;

  /// Null for a person whose report cannot be shared. Its `open` is null while
  /// the newest records are on their way.
  final ({VoidCallback? open})? report;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = student.attendance?.status;
    final (:icon, :label) = status == null
        ? labels.attendanceNotRecorded
        : labels.attendanceStatus(status);
    final name = localizedPersonName(student.name, rtl: labels.rtl);
    return ProgressCard(
      hasControls: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ProgressRowIcon.initial(name),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                MergeSemantics(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(name, style: theme.textTheme.titleSmall),
                      ProgressStatusChip(icon: icon, label: label),
                    ],
                  ),
                ),
                if (correction case final correction?) ProgressNote(correction),
                for (final turn in student.turns) ...[
                  const Divider(height: 17),
                  _Turn(turn: turn, labels: labels),
                ],
                if (report != null || correctButton != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      spacing: 8,
                      children: [
                        Expanded(child: _report(context, name)),
                        if (correctButton case final button?) button,
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _report(BuildContext context, String name) {
    final report = this.report;
    if (report == null) return const SizedBox.shrink();
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        OutlinedButton.icon(
          key: Key('sessionReport-${student.id}'),
          onPressed: report.open,
          icon: const Icon(Icons.description_outlined),
          label: Text(
            labels.text('تقرير', 'Report'),
            semanticsLabel: labels.text('تقرير المتابعة: ${labels.name(name)}',
                'Follow-up report: ${labels.name(name)}'),
          ),
        ),
        if (isReportShared)
          ProgressStatusChip(
            key: Key('reportShared-${student.id}'),
            icon: Icons.ios_share,
            label: labels.text('فُتحت المشاركة', 'Share opened'),
          ),
      ],
    );
  }
}

class _Turn extends StatelessWidget {
  const _Turn({required this.turn, required this.labels});

  final Recitation turn;
  final ProgressLabels labels;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ProgressNote(SessionUiLabels.roundTypeLabel(turn.type, labels.rtl)),
          Wrap(
            spacing: 8,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text(labels.recitationTitle(turn),
                  style: theme.textTheme.titleSmall),
              // A round may be held without grades, so nothing is missing.
              if (turn.grade case final grade?)
                Text(labels.grade(grade), style: theme.textTheme.labelLarge),
            ],
          ),
        ],
      ),
    );
  }
}
