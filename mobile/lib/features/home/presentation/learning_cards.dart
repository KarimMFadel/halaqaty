import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/home/domain/home_layout.dart';
import 'package:halaqaty_mobile/features/home/domain/home_models.dart';
import 'package:halaqaty_mobile/features/home/presentation/home_card.dart';
import 'package:halaqaty_mobile/features/home/presentation/home_charts.dart';
import 'package:halaqaty_mobile/features/home/presentation/home_labels.dart';
import 'package:halaqaty_mobile/features/home/presentation/home_links.dart';
import 'package:halaqaty_mobile/features/home/presentation/home_now.dart';

/// The grades from the lowest to the highest.
const _grades = ['repeat', 'needs_review', 'acceptable', 'good', 'excellent'];

int _levelOf(String grade) => _grades.indexOf(grade) + 1;

/// One card of the learning side, for a part that [learning] has.
Widget learningCard(
  BuildContext context,
  LearningCard card,
  HomeLearning learning,
  HomeLabels labels, {
  required bool isTile,
}) =>
    switch (card) {
      LearningCard.weakGrade => _WeakGradeCard(
          passage: learning.weakGrade!,
          session: learning.session,
          labels: labels,
        ),
      LearningCard.milestone => _MilestoneCard(
          milestone: learning.milestone!, labels: labels, isTile: isTile),
      LearningCard.improvement => _ImprovementCard(
          passage: learning.improvement!, labels: labels, isTile: isTile),
      LearningCard.revision => _RevisionCard(
          revision: learning.revision!, labels: labels, isTile: isTile),
    };

/// A passage whose grade is weak, with what the teacher said about it.
class _WeakGradeCard extends StatelessWidget {
  const _WeakGradeCard({
    required this.passage,
    required this.session,
    required this.labels,
  });

  final HomePassage passage;
  final HomeSession? session;
  final HomeLabels labels;

  @override
  Widget build(BuildContext context) => HomeNow(
        target: session?.startsAt,
        builder: (context, now) {
          final scheme = Theme.of(context).colorScheme;
          final range = labels.range(passage.range);
          return HomeCard(
            key: const Key('homeWeakGrade'),
            icon: Icons.sync,
            title: _title(now),
            says: labels.text('$range تحتاج إلى مراجعة', '$range needs review'),
            tone: HomeCardTone.care,
            onTap: () => openMyRecitation(context, passage.recitationId),
            child: _PassageGrades(
              passage: passage,
              labels: labels,
              color: scheme.care,
              onColor: scheme.onCare,
            ),
          );
        },
      );

  String _title(DateTime now) {
    final startsAt = session?.startsAt;
    if (startsAt == null || session?.state == HomeSessionState.live) {
      return labels.text('راجعه', 'Review it');
    }
    return switch (labels.daysTo(startsAt, now)) {
      0 => labels.text('راجعه قبل جلسة اليوم', "Review before today's session"),
      1 =>
        labels.text('راجعه قبل جلسة الغد', "Review before tomorrow's session"),
      _ => labels.text(
          'راجعه قبل الجلسة القادمة', 'Review before the next session'),
    };
  }
}

/// The grades of a passage with their days, then the teacher's note.
class _PassageGrades extends StatelessWidget {
  const _PassageGrades({
    required this.passage,
    required this.labels,
    required this.color,
    required this.onColor,
  });

  final HomePassage passage;
  final HomeLabels labels;
  final Color color;
  final Color onColor;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 6),
          GradeStairs(
            stairs: [
              for (final step in passage.steps)
                (
                  grade: labels.grade(step.grade),
                  level: _levelOf(step.grade),
                  date: labels.gradeDay(step.completedAt),
                ),
            ],
            color: color,
            onColor: onColor,
            rise: 9,
          ),
          if (passage.note case final note?) ...[
            const SizedBox(height: 6),
            HomeQuote(
              labels.text('معلمك: ${labels.name(note)}',
                  'Teacher: ${labels.name(note)}'),
              color: color,
            ),
          ],
        ],
      );
}

/// A passage whose latest grade is better than the one before it.
class _ImprovementCard extends StatelessWidget {
  const _ImprovementCard({
    required this.passage,
    required this.labels,
    required this.isTile,
  });

  final HomePassage passage;
  final HomeLabels labels;
  final bool isTile;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // A tile has room for the Surah and two grades only.
    final passageName = isTile
        ? labels.surahOf(passage.range.surahId)
        : labels.range(passage.range);
    return HomeCard(
      key: const Key('homeImprovement'),
      icon: Icons.bar_chart,
      title: isTile
          ? labels.text('أداؤك', 'Your grades')
          : labels.text('أداؤك في الموضع نفسه', 'The same passage over time'),
      says: labels.text(
          'تحسّنت في سورة $passageName', 'You improved in $passageName'),
      isTile: isTile,
      onTap: () => openMyRecitation(context, passage.recitationId),
      child: isTile
          ? Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: GradeStairs(
                  stairs: [
                    for (final step in _climb)
                      (
                        grade: labels.grade(step.grade),
                        level: _levelOf(step.grade),
                        date: null,
                      ),
                  ],
                  color: scheme.primary,
                  onColor: scheme.onPrimary,
                  rise: 7,
                ),
              ),
            )
          : _PassageGrades(
              passage: passage,
              labels: labels,
              color: scheme.primary,
              onColor: scheme.onPrimary,
            ),
    );
  }

  /// The latest grade, after the first one that it is better than.
  List<HomeGradeStep> get _climb {
    final latest = passage.steps.last;
    final lower = passage.steps
        .where((step) => _levelOf(step.grade) < _levelOf(latest.grade))
        .firstOrNull;
    return [if (lower != null) lower, latest];
  }
}

class _MilestoneCard extends StatelessWidget {
  const _MilestoneCard({
    required this.milestone,
    required this.labels,
    required this.isTile,
  });

  final HomeMilestone milestone;
  final HomeLabels labels;
  final bool isTile;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (:surahId, :ayahCount, :covered) = milestone;
    final surah = labels.surahOf(surahId);
    final left = labels.count(HomeCount.ayah, ayahCount - covered);
    return HomeCard(
      key: const Key('homeMilestone'),
      icon: Icons.outlined_flag,
      title:
          labels.text('أقرب إنجاز', isTile ? 'Milestone' : 'Closest milestone'),
      says: covered * 2 >= ayahCount
          ? labels.text(
              'بقي $left وتكمل سورة $surah', '$left left to complete $surah')
          : labels.text(
              'تلوت ${labels.count(HomeCount.ayah, covered, isObject: true)} من سورة $surah',
              '${labels.count(HomeCount.ayah, covered)} recited of $surah'),
      tone: isTile ? HomeCardTone.plain : HomeCardTone.lead,
      isTile: isTile,
      onTap: () => openMySurah(context, surahId),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 8),
          AyahMarks(total: ayahCount, covered: covered, isTile: isTile),
          const SizedBox(height: 4),
          Text(
            labels.text(
                'تلوت $covered من $ayahCount '
                    '${labels.noun(HomeCount.ayah, ayahCount)}',
                '$covered of $ayahCount Ayahs recited'),
            style: Theme.of(context).textTheme.homeNote?.copyWith(
                color: isTile ? scheme.onSurfaceVariant : scheme.onSurface),
          ),
        ],
      ),
    );
  }
}

/// The memorised Surahs by days since they were last revised.
class _RevisionCard extends StatelessWidget {
  const _RevisionCard({
    required this.revision,
    required this.labels,
    required this.isTile,
  });

  final HomeRevision revision;
  final HomeLabels labels;
  final bool isTile;

  @override
  Widget build(BuildContext context) {
    final text = labels.text;
    final (:upTo7, :upTo14, :upTo21, :under30, :stale) = revision;
    final groups = [
      (surahs: upTo7, days: '7', words: text('حتى 7', 'up to 7')),
      (surahs: upTo14, days: '14', words: text('حتى 14', 'up to 14')),
      (surahs: upTo21, days: '21', words: text('حتى 21', 'up to 21')),
      (surahs: under30, days: '30', words: text('حتى 30', 'up to 30')),
      if (stale > 0)
        (surahs: stale, days: '+30', words: text('بعد 30', 'over 30')),
    ];
    final most = groups
        .map((group) => group.surahs)
        .reduce((most, surahs) => surahs > most ? surahs : most);
    final due = labels.count(HomeCount.surah, stale);
    final scheme = Theme.of(context).colorScheme;
    return HomeCard(
      key: const Key('homeRevision'),
      icon: Icons.sync,
      title: text('محفوظك', 'Memorized'),
      says: stale == 0
          ? text('راجعت كل محفوظك خلال 30 يومًا', 'All revised within 30 days')
          : text('$due لم ${stale == 2 ? 'تراجعهما' : 'تراجعها'} منذ 30 يومًا',
              '$due due for revision'),
      isTile: isTile,
      onTap: () => openQuranMap(context),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 6),
          Semantics(
            label:
                '${text('عدد السور حسب الأيام منذ آخر مراجعة:', 'Surahs by days since last revision:')} '
                '${groups.map((group) => '${group.surahs} ${group.words}').join(text('، ', ', '))}',
            excludeSemantics: true,
            child: HomeColumns(
              height: isTile ? 28 : 56,
              columns: [
                for (final group in groups)
                  (
                    value: '${group.surahs}',
                    label: group.days,
                    height: most == 0 ? 0 : group.surahs / most,
                    filled: 1,
                    isDue: group.days == '+30',
                  ),
              ],
            ),
          ),
          if (!isTile)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                text('سور، حسب أيام آخر مراجعة',
                    'Surahs, by days since revision'),
                style: Theme.of(context)
                    .textTheme
                    .homeNote
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
        ],
      ),
    );
  }
}

/// The 30 Juz' of the person's journey: "recited", never "memorized". It is
/// the only chart that may be empty.
class JourneyCard extends StatelessWidget {
  const JourneyCard({super.key, required this.juz, required this.labels});

  final List<double> juz;
  final HomeLabels labels;

  @override
  Widget build(BuildContext context) {
    final isEmpty = juz.every((share) => share <= 0);
    return HomeCard(
      key: const Key('homeJourney'),
      icon: Icons.menu_book_outlined,
      title: labels.text('رحلتك في القرآن', 'Your journey'),
      says: labels.journey(juz),
      onTap: isEmpty ? null : () => openQuranMap(context),
      child: Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Semantics(
          label: isEmpty ? null : labels.journeyChart(juz),
          child: JuzStrip(juz),
        ),
      ),
    );
  }
}

/// One line of encouragement from the student's own past (FR-014).
class Encouragement extends StatelessWidget {
  const Encouragement({
    super.key,
    required this.icon,
    required this.says,
    this.onTap,
  });

  final IconData icon;
  final String says;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.softFill,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: MergeSemantics(
        child: Semantics(
          button: onTap != null,
          child: InkWell(
            onTap: onTap,
            child: Container(
              constraints: BoxConstraints(minHeight: onTap == null ? 0 : 48),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              child: Row(
                spacing: 8,
                children: [
                  Icon(icon, size: 20, color: scheme.onSoftFill),
                  Expanded(
                    child: Text(
                      says,
                      style: Theme.of(context)
                          .textTheme
                          .titleSmall
                          ?.copyWith(color: scheme.onSoftFill, height: 1.35),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
