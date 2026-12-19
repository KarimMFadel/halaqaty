import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_models.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';

/// One session with its attendance status and completed recitations.
class SessionHistoryCard extends StatelessWidget {
  const SessionHistoryCard({
    super.key,
    required this.session,
    required this.labels,
  });

  final SessionHistoryItem session;
  final ProgressLabels labels;

  @override
  Widget build(BuildContext context) {
    final status = labels.attendance(session);
    final largeText = usesLargeText(context);
    final chip = ProgressStatusChip(icon: status.icon, label: status.label);
    return MergeSemantics(
      child: ProgressCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ProgressRowIcon(status.icon),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        session.circleName,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      ProgressNote(labels.date(session.startedAt)),
                    ],
                  ),
                ),
                if (!largeText) ...[const SizedBox(width: 8), chip],
              ],
            ),
            const SizedBox(height: 8),
            if (largeText) ...[chip, const SizedBox(height: 8)],
            if (session.recitations.isEmpty)
              ProgressNote(
                  labels.text('دون تلاوة مكتملة', 'No completed recitation')),
            for (final recitation in session.recitations)
              ProgressNote(labels.facts([
                labels.recitationTitle(recitation),
                labels.text('تلاوة مكتملة', 'completed recitation'),
              ])),
            if (!session.isAttendanceRecorded)
              ProgressNote(labels.text(
                  'لا تدخل في نسب الحضور.', 'Not counted in the rates.')),
          ],
        ),
      ),
    );
  }
}

/// One recitation with its grade. The whole row opens its detail.
class RecitationRow extends StatelessWidget {
  const RecitationRow({
    super.key,
    required this.recitation,
    required this.labels,
    required this.onTap,
  });

  final Recitation recitation;
  final ProgressLabels labels;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: ProgressCard(
          onTap: onTap,
          child: Row(
            children: [
              const ProgressRowIcon(Icons.menu_book_outlined),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      labels.recitationTitle(recitation),
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    ProgressNote(labels.recitationFacts(recitation)),
                    ProgressNote(recitation.isHidden
                        ? labels.text(
                            'التقييم والملاحظة مخفيان', 'Grade and note hidden')
                        : '${labels.text('التقييم', 'Grade')}: '
                            '${labels.grade(recitation.grade)}'),
                  ],
                ),
              ),
              // Material mirrors this direction-aware icon once for RTL.
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}
