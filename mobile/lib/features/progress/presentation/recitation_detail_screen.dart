import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_models.dart';
import 'package:halaqaty_mobile/features/progress/presentation/next_assignment_card.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';
import 'package:halaqaty_mobile/features/progress/presentation/student_frame.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

/// One of the signed-in student's recitations, with its grade and note.
class RecitationDetailScreen extends ConsumerWidget {
  const RecitationDetailScreen({
    super.key,
    required this.recitationId,
    required this.onOpenSurah,
  });

  final String recitationId;
  final ValueChanged<int> onOpenSurah;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final labels = watchMyProgressLabels(context, ref);
    final provider = myRecitationProvider(recitationId);
    return ProgressScaffold(
      title: labels.text('تفاصيل التلاوة', 'Recitation detail'),
      slivers: [
        ProgressLoadSliver(
          key: ValueKey(provider),
          state: ref.watch(provider),
          labels: labels,
          onRetry: ref.read(provider.notifier).load,
          unavailableTitle:
              labels.text('التلاوة غير متاحة', 'Recitation not available'),
          builder: (pages) => _RecitationBody(
            recitation: pages.single,
            underGrade: NextAssignmentCard(
                circleId: pages.single.circleId, labels: labels),
            labels: labels,
            onOpenSurah: onOpenSurah,
          ),
        ),
      ],
    );
  }
}

/// A recitation from a staff list. Staff have no endpoint for a single record,
/// so this shows what the list returned.
class StudentRecitationScreen extends ConsumerWidget {
  const StudentRecitationScreen({
    super.key,
    required this.student,
    required this.recitation,
    required this.onOpenSurah,
  });

  final StaffStudent student;
  final Recitation recitation;
  final ValueChanged<int> onOpenSurah;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final labels = watchMyProgressLabels(context, ref);
    return StudentFrame(
      student: student,
      title: labels.text('تفاصيل التلاوة', 'Recitation detail'),
      labels: labels,
      slivers: [
        _RecitationBody(
          recitation: recitation,
          labels: labels,
          onOpenSurah: onOpenSurah,
        ),
      ],
    );
  }
}

class _RecitationBody extends StatelessWidget {
  const _RecitationBody({
    required this.recitation,
    this.underGrade,
    required this.labels,
    required this.onOpenSurah,
  });

  final Recitation recitation;
  final Widget? underGrade;
  final ProgressLabels labels;
  final ValueChanged<int> onOpenSurah;

  @override
  Widget build(BuildContext context) => SliverList.list(children: [
        RecitationFacts(recitation: recitation, labels: labels),
        if (underGrade case final underGrade?) underGrade,
        OutlinedButton(
          onPressed: () => onOpenSurah(recitation.surahId),
          child: Text(switch (recitation.toSurahNameArabic) {
            null => labels.text('عرض السورة', 'View Surah'),
            _ => labels.text('عرض سورة ${recitation.surahNameArabic}',
                'View ${recitation.surahNameTransliterated}'),
          }),
        ),
      ]);
}

/// Everything recorded about one recitation. A missing grade or note is
/// stated, never left blank.
class RecitationFacts extends StatelessWidget {
  const RecitationFacts({
    super.key,
    required this.recitation,
    required this.labels,
  });

  final Recitation recitation;
  final ProgressLabels labels;

  @override
  Widget build(BuildContext context) {
    final note = recitation.notes?.trim() ?? '';
    return ProgressCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Row(
            children: [
              const ProgressRowIcon(Icons.menu_book_outlined),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      labels.recitationTitle(recitation),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    ProgressNote(labels.facts([
                      SessionUiLabels.roundTypeLabel(
                          recitation.type, labels.rtl),
                      labels.name(recitation.circleName),
                      labels.date(recitation.completedAt, withYear: true),
                    ])),
                  ],
                ),
              ),
            ],
          ),
          if (recitation.isHidden)
            Text(labels.text(
                'حُدّث التقييم أو الملاحظة بعد انتهاء صلاحية وصولك، لذا أُخفي كلاهما.',
                'The grade or note was updated after your access ended. Both are hidden.'))
          else ...[
            _fact(context, labels.text('التقييم', 'Grade'),
                labels.grade(recitation.grade)),
            _fact(context, labels.text('ملاحظة المعلم', 'Teacher note'),
                note.isEmpty ? labels.text('لا توجد ملاحظة', 'No note') : note),
          ],
        ],
      ),
    );
  }

  Widget _fact(BuildContext context, String name, String value) =>
      MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(name, style: Theme.of(context).textTheme.labelLarge),
            Text(value, style: Theme.of(context).textTheme.bodyMedium),
          ],
        ),
      );
}
