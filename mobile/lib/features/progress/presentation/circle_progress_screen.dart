import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/deleted_user.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_load_controller.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';
import 'package:halaqaty_mobile/features/progress/domain/circle_progress.dart';
import 'package:halaqaty_mobile/features/progress/domain/surah_search.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_search_field.dart';
import 'package:halaqaty_mobile/features/progress/presentation/student_frame.dart';
import 'package:halaqaty_mobile/features/progress/presentation/student_progress_screen.dart';

/// A circle's students and weak Surahs over 30 days, for its current or former
/// staff.
class CircleProgressScreen extends ConsumerWidget {
  const CircleProgressScreen({
    super.key,
    required this.circleId,
    required this.circleName,
  });

  final String circleId;
  final String circleName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final labels = watchMyProgressLabels(context, ref);
    final title = labels.text('تقدم الحلقة', 'Circle progress');
    final provider = circleProgressProvider(circleId);
    final state = ref.watch(provider);
    if (state.failure == ProgressFailure.unavailable) {
      return ProgressScaffold(title: title, slivers: [
        SliverToBoxAdapter(child: ProgressUnavailable(labels: labels)),
      ]);
    }
    final insights = _insights(ref, labels);
    final accessUntil = state.pages.lastOrNull?.accessUntil;
    return ProgressScaffold(
      title: title,
      subtitle: circleName,
      slivers: [
        if (accessUntil != null)
          ReadOnlyNote(accessUntil: accessUntil, labels: labels),
        ProgressLoadSliver(
          key: ValueKey(provider),
          state: state,
          labels: labels,
          onRetry: ref.read(provider.notifier).load,
          builder: (pages) => _students(context, ref, pages.last, labels),
        ),
        // One logo at a time: both load at once, the students show first.
        if (state.pages.isNotEmpty || state.failure != null) insights,
      ],
    );
  }

  Widget _students(
    BuildContext context,
    WidgetRef ref,
    CircleProgress progress,
    ProgressLabels labels,
  ) {
    final CircleProgress(:students, :accessUntil) = progress;
    if (students.isEmpty) {
      return SliverToBoxAdapter(
        child: ProgressMessage(
          title: labels.text('لا يوجد طلاب بعد', 'No students yet'),
          hint: labels.text('سيظهر طلاب الحلقة هنا بعد انضمامهم.',
              'Students appear here after they join.'),
        ),
      );
    }
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final query = ref.watch(studentQueryProvider(circleId));
    void search(String query) =>
        ref.read(studentQueryProvider(circleId).notifier).state = query;
    final matches = [
      for (final student in students)
        if (matchesName(
            query, localizedPersonName(student.displayName, rtl: rtl)))
          student,
    ];
    return SliverMainAxisGroup(slivers: [
      SliverList.list(children: [
        Text(
          accessUntil == null
              ? labels.text('آخر 30 يومًا', 'Last 30 days')
              : labels.text(
                  'آخر 30 يومًا من وصولك', 'Your last 30 days of access'),
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 8),
        ProgressSearchField(
          fieldKey: const Key('studentSearch'),
          label: labels.text('ابحث عن طالب', 'Search students'),
          query: query,
          onChanged: search,
        ),
        const SizedBox(height: 12),
      ]),
      if (matches.isEmpty)
        SliverToBoxAdapter(
          child: ProgressNoResults(
            hint: labels.text('ابحث باسم الطالب.', 'Search by student name.'),
            labels: labels,
            onClear: () => search(''),
          ),
        )
      else
        SliverList.builder(
          itemCount: matches.length,
          itemBuilder: (context, index) => _StudentRow(
            key: Key('circleStudent-${matches[index].studentId}'),
            student: matches[index],
            labels: labels,
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => StudentProgressScreen(
                student: StaffStudent(
                  id: matches[index].studentId,
                  name: matches[index].displayName,
                  circleId: circleId,
                  circleName: circleName,
                  accessUntil: accessUntil,
                ),
              ),
            )),
          ),
        ),
    ]);
  }

  Widget _insights(WidgetRef ref, ProgressLabels labels) {
    final provider = surahInsightsProvider(circleId);
    return SliverMainAxisGroup(slivers: [
      SliverPadding(
        padding: const EdgeInsets.only(top: 8),
        sliver: SliverToBoxAdapter(
          child: SectionHeader(
              title: labels.text(
                  'سور تحتاج إلى عناية', 'Surahs needing attention')),
        ),
      ),
      ProgressLoadSliver(
        key: ValueKey(provider),
        state: ref.watch(provider),
        labels: labels,
        onRetry: ref.read(provider.notifier).load,
        builder: (pages) {
          final insights = pages.single;
          if (insights.isEmpty) {
            return SliverToBoxAdapter(
              child: ProgressNote(labels.text(
                  'لا توجد تقييمات ضعيفة في هذه الفترة.',
                  'No weak grades in this period.')),
            );
          }
          return SliverList.builder(
            itemCount: insights.length,
            itemBuilder: (_, index) =>
                _InsightCard(insight: insights[index], labels: labels),
          );
        },
      ),
    ]);
  }
}

class _StudentRow extends StatelessWidget {
  const _StudentRow({
    super.key,
    required this.student,
    required this.labels,
    required this.onTap,
  });

  final CircleStudent student;
  final ProgressLabels labels;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final lastPracticedAt = student.lastPracticedAt;
    final name = localizedPersonName(student.displayName, rtl: labels.rtl);
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: ProgressCard(
          onTap: onTap,
          child: Row(
            children: [
              ProgressRowIcon.initial(name),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(name, style: Theme.of(context).textTheme.titleSmall),
                    if (student.isActiveMember == false)
                      ProgressStatusChip(
                        icon: Icons.logout,
                        label: labels.text(
                            'ليس عضوًا حاليًا', 'Not a current member'),
                      ),
                    ProgressNote(lastPracticedAt == null
                        ? labels.text(
                            'لا توجد تلاوات بعد', 'No recitations yet')
                        : '${labels.text('آخر تلاوة', 'Last recitation')}: '
                            '${labels.date(lastPracticedAt)}'),
                    ProgressNote(labels.rateWithCounts(
                        labels.text('الحضور', 'Attendance'),
                        student.attendance)),
                    ProgressNote(labels.rateWithCounts(
                        labels.text('التسميع', 'Practice'), student.practice)),
                    if (student.mayNeedSupport) ..._support(),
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

  List<Widget> _support() {
    final count = student.sessionsWithoutRecitation;
    return [
      const SizedBox(height: 2),
      ProgressStatusChip(
        icon: Icons.favorite_border,
        label: labels.text('قد يحتاج إلى دعم', 'May need support'),
      ),
      if (count != null)
        ProgressNote(labels.text(
            'حضر ${labels.sessions(count)} دون تلاوة مكتملة.',
            'Attended ${labels.sessions(count)} without a completed recitation.')),
    ];
  }
}

class _InsightCard extends StatelessWidget {
  const _InsightCard({required this.insight, required this.labels});

  final SurahInsight insight;
  final ProgressLabels labels;

  @override
  Widget build(BuildContext context) {
    final grades = insight.weakGradeCount;
    final students = insight.studentCount;
    return MergeSemantics(
      child: ProgressCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(labels.surah(insight.nameArabic, insight.nameTransliterated),
                style: Theme.of(context).textTheme.titleSmall),
            ProgressNote(labels.facts([
              labels.text('تقييمات «يحتاج مراجعة» أو «إعادة»: $grades',
                  '“Needs review” or “Repeat” grades: $grades'),
              labels.text('عدد الطلاب: $students', 'students: $students'),
            ])),
          ],
        ),
      ),
    );
  }
}
