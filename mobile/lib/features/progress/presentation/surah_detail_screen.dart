import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_load_controller.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_models.dart';
import 'package:halaqaty_mobile/features/progress/presentation/assessment_card.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_records.dart';
import 'package:halaqaty_mobile/features/progress/presentation/student_frame.dart';

/// One Surah of the signed-in student, or of [student] for circle staff.
class SurahDetailScreen extends ConsumerWidget {
  const SurahDetailScreen({
    super.key,
    required this.surahId,
    required this.onOpenRecitation,
    this.circleId,
    this.student,
  });

  final int surahId;

  /// The signed-in student's circle. Null combines all circles.
  final String? circleId;
  final StaffStudent? student;
  final ValueChanged<Recitation> onOpenRecitation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final labels = watchMyProgressLabels(context, ref);
    final scope = _scope(ref);
    final provider = surahProvider((scope: scope, surahId: surahId));
    final state = ref.watch(provider);
    final ProgressLoadController(:load, :reload) = ref.read(provider.notifier);
    return StudentFrame(
      student: student,
      title: labels.text('تفاصيل السورة', 'Surah detail'),
      labels: labels,
      slivers: [
        ProgressLoadSliver(
          key: ValueKey(provider),
          state: state,
          labels: labels,
          onRetry: load,
          builder: (pages) {
            final recitations = [for (final page in pages) ...page.recitations];
            return SliverMainAxisGroup(slivers: [
              if (state.failure != null && !state.hasMore)
                SliverToBoxAdapter(
                    child: _RefreshFailed(labels: labels, onRetry: reload)),
              SliverToBoxAdapter(
                child: SurahSummary(
                  // Every page repeats the summary; the last is the newest.
                  detail: pages.last,
                  scopeName: _scopeName(ref, scope, labels),
                  labels: labels,
                  assessment: _assessment(ref, pages.last, labels),
                ),
              ),
              if (recitations.isEmpty && !state.hasMore)
                SliverToBoxAdapter(
                  child: ProgressNote(labels.text(
                      'لا توجد تلاوات لهذه السورة بعد.',
                      'No recitations for this Surah yet.')),
                )
              else
                ProgressPagedList(
                  itemCount: recitations.length,
                  itemBuilder: (_, index) => RecitationRow(
                    key: Key('recitation-${recitations[index].id}'),
                    recitation: recitations[index],
                    labels: labels,
                    onTap: () => onOpenRecitation(recitations[index]),
                  ),
                  state: state,
                  onLoadMore: load,
                  labels: labels,
                ),
            ]);
          },
        ),
      ],
    );
  }

  /// Staff follow the circles chosen on the student's screen, which return to
  /// their own circle when the teacher role ends.
  ProgressScope _scope(WidgetRef ref) => switch (student) {
        null => (studentId: null, circleId: circleId, allCircles: false),
        final student => ref.watch(progressViewProvider(student.key)
            .select((view) => view.scopeOf(ProgressTab.map))),
      };

  Widget? _assessment(
      WidgetRef ref, SurahDetail detail, ProgressLabels labels) {
    final student = this.student;
    if (student == null) return null;
    final provider =
        assessmentProvider((student: student.key, surahId: surahId));
    final state = ref.watch(provider);
    final wasRefused = state.failure == ProgressFailure.unavailable;
    if (!detail.canAssess && !wasRefused) return null;
    return AssessmentCard(
      state: state,
      isSuggested: detail.isAssessmentSuggested,
      canAssess: detail.canAssess && !wasRefused,
      controller: ref.read(provider.notifier),
      labels: labels,
    );
  }

  /// Null when the frame already names the circle, or until its name is known.
  String? _scopeName(
      WidgetRef ref, ProgressScope scope, ProgressLabels labels) {
    if (scope.circleId == null || scope.allCircles) {
      return labels.text('كل الحلقات', 'All circles');
    }
    if (student != null) return null;
    for (final circle in ref.watch(myCirclesProvider).pages.expand((p) => p)) {
      if (circle.circleId == circleId) return labels.name(circle.circleName);
    }
    return null;
  }
}

/// Says that the Surah on screen may be older than the decision just sent.
class _RefreshFailed extends StatelessWidget {
  const _RefreshFailed({required this.labels, required this.onRetry});

  final ProgressLabels labels;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: Row(
          children: [
            Expanded(
              child: ProgressNote(labels.text('تعذر تحديث بيانات السورة.',
                  'Could not refresh this Surah.')),
            ),
            TextButton(
              key: const Key('surahRefresh'),
              onPressed: onRetry,
              child: Text(labels.text('إعادة المحاولة', 'Retry')),
            ),
          ],
        ),
      );
}

/// Status, coverage, reminder, and decisions for one Surah, ending with the
/// heading of its recitations.
class SurahSummary extends StatelessWidget {
  const SurahSummary({
    super.key,
    required this.detail,
    required this.labels,
    this.scopeName,
    this.assessment,
  });

  final SurahDetail detail;
  final String? scopeName;
  final ProgressLabels labels;

  /// Where a teacher records a decision.
  final Widget? assessment;

  @override
  Widget build(BuildContext context) {
    final surah = detail.surah;
    final name = labels.surah(surah.nameArabic, surah.nameTransliterated);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          labels.facts([
            labels.text('سورة $name', name),
            if (scopeName case final scopeName?) scopeName,
          ]),
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 12),
        _CoverageCard(detail: detail, labels: labels),
        if (surah.lastRevision case final revision?)
          ProgressCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(labels.lastRevision(revision),
                    style: Theme.of(context).textTheme.titleSmall),
                ProgressNote(labels.facts([
                  labels.date(revision.at, withYear: true),
                  if (surah.isStale)
                    labels.text('حان وقت المراجعة، وتبقى السورة محفوظة.',
                        'Time for a revision. The Surah stays memorized.'),
                ])),
              ],
            ),
          ),
        if (assessment case final assessment?) assessment,
        const SizedBox(height: 8),
        SectionHeader(title: labels.text('التقييمات', 'Assessments')),
        if (detail.assessments.isEmpty)
          ProgressNote(
              labels.text('لا توجد تقييمات بعد.', 'No assessments yet.')),
        for (final assessment in detail.assessments)
          ProgressCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(labels.outcome(assessment.outcome),
                    style: Theme.of(context).textTheme.titleSmall),
                ProgressNote(labels.facts([
                  '${labels.text('المعلم', 'Teacher')}: '
                      '${labels.name(assessment.teacherName)}',
                  labels.name(assessment.circleName),
                  labels.date(assessment.assessedAt),
                ])),
              ],
            ),
          ),
        const SizedBox(height: 16),
        SectionHeader(title: labels.text('التلاوات', 'Recitations')),
      ],
    );
  }
}

class _CoverageCard extends StatelessWidget {
  const _CoverageCard({required this.detail, required this.labels});

  final SurahDetail detail;
  final ProgressLabels labels;

  @override
  Widget build(BuildContext context) {
    final surah = detail.surah;
    final status = labels.surahStatus(surah.status);
    final remaining = detail.remainingRanges;
    return ProgressCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(labels.text('التغطية المسجلة', 'Recorded coverage'),
                      style: Theme.of(context).textTheme.titleSmall),
                  ProgressNote(labels.coverage(surah)),
                ],
              ),
              ProgressStatusChip(icon: status.icon, label: status.label),
            ],
          ),
          CoverageBar(percent: surah.coveragePercent),
          if (detail.coveredRanges.isNotEmpty)
            ProgressNote('${labels.text('مسموع', 'Recited')}: '
                '${labels.ranges(detail.coveredRanges)}'),
          if (detail.coveredRanges.isNotEmpty && remaining.isNotEmpty)
            ProgressNote('${labels.text('متبقٍ', 'Remaining')}: '
                '${labels.ranges(remaining)}'),
          if (surah.hasOnlyTests)
            ProgressNote(labels.text(
                'التلاوة المسجلة اختبار فقط، والاختبار لا يغيّر حالة السورة.',
                'Only a test recitation is recorded, and a test does not change the Surah status.')),
          ProgressNote(labels.text('التغطية لا تحدد الحفظ؛ القرار للمعلم.',
              'Coverage does not decide memorization; the teacher does.')),
        ],
      ),
    );
  }
}
