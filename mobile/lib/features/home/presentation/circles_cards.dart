import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/home/domain/home_layout.dart';
import 'package:halaqaty_mobile/features/home/domain/home_models.dart';
import 'package:halaqaty_mobile/features/home/presentation/home_card.dart';
import 'package:halaqaty_mobile/features/home/presentation/home_charts.dart';
import 'package:halaqaty_mobile/features/home/presentation/home_labels.dart';
import 'package:halaqaty_mobile/features/home/presentation/home_links.dart';
import 'package:halaqaty_mobile/features/home/presentation/home_menu.dart';

/// One tile of the circles side, for a part that [circles] has.
Widget circlesCard(
  CirclesCard card,
  HomeCircles circles,
  HomeLabels labels, {
  required bool isTile,
}) =>
    switch (card) {
      CirclesCard.lastSessions => _LastSessionsCard(
          last: circles.lastSessions!, labels: labels, isTile: isTile),
      CirclesCard.needsYou => _NeedsYouCard(
          students: circles.needsYou, labels: labels, isTile: isTile),
      CirclesCard.goodNews =>
        _GoodNewsCard(news: circles.goodNews!, labels: labels, isTile: isTile),
    };

/// Everything in all circles that needs this person's answer.
class WaitingCard extends StatelessWidget {
  const WaitingCard({
    super.key,
    required this.waiting,
    required this.canAssess,
    required this.labels,
    required this.isStacked,
  });

  final HomeWaiting waiting;
  final bool canAssess;
  final HomeLabels labels;
  final bool isStacked;

  @override
  Widget build(BuildContext context) {
    final text = labels.text;
    final title =
        text('بانتظارك في كل حلقاتك', 'Waiting for you in all circles');
    if (waiting.count == 0) {
      return HomeCard(
        key: const Key('homeNothingWaiting'),
        icon: Icons.check,
        title: title,
        says: text('لا شيء بانتظارك', 'Nothing is waiting for you'),
        tone: HomeCardTone.lead,
        child: Text(
          canAssess
              ? text('رددت على كل الطلبات والأعذار، وقيّمت كل السور.',
                  'Requests and excuses are answered, and Surahs are assessed.')
              : text('رددت على كل الطلبات والأعذار.',
                  'Requests and excuses are answered.'),
          style: Theme.of(context).textTheme.homeNote,
        ),
      );
    }
    final kinds = _kinds(context);
    return HomeCard(
      key: const Key('homeWaiting'),
      icon: Icons.outlined_flag,
      title: title,
      says: labels.needAnswer(waiting.count),
      child: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Column(
          spacing: homeGap,
          children: [
            for (var i = 0; i < kinds.length; i += isStacked ? 1 : 2)
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: homeGap,
                  children: [
                    for (final kind in kinds.skip(i).take(isStacked ? 1 : 2))
                      Expanded(child: kind),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _kinds(BuildContext context) {
    final text = labels.text;
    final (:joinRequests, :excuses, :assessments) = waiting;
    String circle(HomeCircleCount circle) =>
        '${labels.name(circle.circleName)} (${circle.count})';
    return [
      if (joinRequests.isNotEmpty)
        _WaitingKind(
          key: const Key('homeJoinRequests'),
          count: joinRequests.total,
          label: labels.noun(HomeCount.joinRequest, joinRequests.total),
          entries: [
            for (final entry in joinRequests)
              (
                label: circle(entry),
                onOpen: () => openJoinRequests(context, entry)
              ),
          ],
        ),
      if (excuses.isNotEmpty)
        _WaitingKind(
          key: const Key('homeExcuses'),
          count: excuses.total,
          label: labels.noun(HomeCount.excuse, excuses.total),
          entries: [
            for (final entry in excuses)
              (label: circle(entry), onOpen: () => openExcuses(context, entry)),
          ],
        ),
      if (assessments.isNotEmpty)
        _WaitingKind(
          key: const Key('homeAssessments'),
          count: assessments.length,
          label: text(
              '${labels.noun(HomeCount.surah, assessments.length)} بانتظار تقييمك',
              '${labels.noun(HomeCount.surah, assessments.length)} to assess'),
          entries: [
            for (final entry in assessments)
              (
                label: labels.facts([
                  labels.person(entry.student.name),
                  labels.surahOf(entry.surahId),
                ]),
                onOpen: () => openAssessment(context, entry),
              ),
          ],
        ),
    ];
  }
}

/// How many entries of one kind wait, which opens them.
class _WaitingKind extends StatelessWidget {
  const _WaitingKind({
    super.key,
    required this.count,
    required this.label,
    required this.entries,
  });

  final int count;
  final String label;
  final List<HomeEntry> entries;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return HomeMenu(
      entries: entries,
      builder: (context, open) => Material(
        color: scheme.softFill,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: MergeSemantics(
          child: Semantics(
            button: true,
            child: InkWell(
              onTap: open,
              child: Container(
                constraints: const BoxConstraints(minHeight: 56),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Row(
                  spacing: 10,
                  children: [
                    Text(
                      '$count',
                      style: textTheme.titleLarge?.copyWith(
                          fontSize: 28, height: 1.1, color: scheme.onSoftFill),
                    ),
                    Expanded(
                      child: Text(label,
                          style: textTheme.homeNote
                              ?.copyWith(color: scheme.onSurface)),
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
}

/// How many attended and recited in the last sessions of one circle.
class _LastSessionsCard extends StatelessWidget {
  const _LastSessionsCard({
    required this.last,
    required this.labels,
    required this.isTile,
  });

  final HomeLastSessions last;
  final HomeLabels labels;
  final bool isTile;

  @override
  Widget build(BuildContext context) {
    final text = labels.text;
    final (circleId: _, :circleName, :sessions) = last;
    final latest = sessions.last;
    final earlier = sessions.take(sessions.length - 1);
    final isHighest = earlier.isNotEmpty &&
        earlier.every((session) => session.recited < latest.recited);
    final name = labels.name(circleName);
    final recited = [
      for (final session in sessions)
        text('${session.recited} من ${session.attended}',
            '${session.recited} of ${session.attended}')
    ].join(text('، ', ', '));
    return HomeCard(
      key: const Key('homeLastSessions'),
      icon: Icons.bar_chart,
      title: isTile || sessions.length == 1
          ? name
          : text(
              '$name، آخر ${labels.count(HomeCount.session, sessions.length, isObject: true)}',
              '$name, last ${sessions.length}'),
      says: text('تلا ${latest.recited} من ${latest.students}',
              '${latest.recited} of ${latest.students} recited') +
          (isHighest ? text('، أعلى عدد', ', a new high') : ''),
      isTile: isTile,
      onTap: () => openLastSession(context, last),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 6),
          Semantics(
            label: text('من تلا ممن حضر، من الأقدم: $recited',
                'Recited of those who attended, oldest first: $recited'),
            excludeSemantics: true,
            child: HomeColumns(
              height: 42,
              columns: [
                for (final session in sessions)
                  (
                    value: '${session.recited}',
                    label: null,
                    height: _share(session.attended, session.students),
                    filled: _share(session.recited, session.attended),
                    isDue: false,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 12,
            children: [
              _LegendMark(text('تلا', 'Recited'), isFilled: true),
              _LegendMark(text('حضر فقط', 'Attended only'), isFilled: false),
            ],
          ),
        ],
      ),
    );
  }

  static double _share(int part, int whole) =>
      whole == 0 ? 0 : (part / whole).clamp(0, 1).toDouble();
}

class _LegendMark extends StatelessWidget {
  const _LegendMark(this.label, {required this.isFilled});

  final String label;
  final bool isFilled;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 5,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: isFilled ? scheme.primary : null,
            border:
                Border.all(color: isFilled ? scheme.primary : scheme.outline),
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        Flexible(
          child: Text(
            label,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(height: 1.4, color: scheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}

/// Students without a recitation for long, the longest first.
class _NeedsYouCard extends StatelessWidget {
  const _NeedsYouCard({
    required this.students,
    required this.labels,
    required this.isTile,
  });

  final List<HomeNeedsYou> students;
  final HomeLabels labels;
  final bool isTile;

  @override
  Widget build(BuildContext context) {
    final text = labels.text;
    final others = labels
        .names([for (final entry in students.skip(1)) entry.student.name]);
    return HomeMenu(
      entries: [
        for (final entry in students)
          (
            label: labels.facts([
              labels.person(entry.student.name),
              labels.name(entry.circleName),
            ]),
            onOpen: () => openStudent(context, entry.student,
                circleId: entry.circleId, circleName: entry.circleName),
          ),
      ],
      builder: (context, open) => HomeCard(
        key: const Key('homeNeedsYou'),
        icon: Icons.favorite_border,
        title: text('من يحتاج إليك', 'Who needs you'),
        says: _says(students.first),
        tone: HomeCardTone.care,
        isTile: isTile,
        onTap: open,
        child: others.isEmpty
            ? null
            : Align(
                alignment: AlignmentDirectional.bottomStart,
                heightFactor: isTile ? null : 1,
                child: Text(
                  text('أيضًا: $others', 'Also $others'),
                  style: Theme.of(context).textTheme.homeNote?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              ),
      ),
    );
  }

  String _says(HomeNeedsYou entry) {
    final name = labels.person(entry.student.name);
    final days = labels.count(HomeCount.day, entry.daysSince, isObject: true);
    return entry.hasRecited
        ? labels.text(
            'آخر تلاوة: $name، قبل $days', '$name: last recitation $days ago')
        : labels.text('$name: لا تلاوة منذ الانضمام قبل $days',
            '$name: no recitation since joining $days ago');
  }
}

/// Students who finished a Surah this week, with no weak grade left in it.
class _GoodNewsCard extends StatelessWidget {
  const _GoodNewsCard({
    required this.news,
    required this.labels,
    required this.isTile,
  });

  final HomeGoodNews news;
  final HomeLabels labels;
  final bool isTile;

  @override
  Widget build(BuildContext context) {
    final text = labels.text;
    final (:studentCount, :students) = news;
    final names = labels.names(
        [for (final completion in students) completion.student.name],
        total: studentCount);
    final count = labels.count(HomeCount.student, studentCount);
    final only = studentCount == 1 ? students.firstOrNull : null;
    final circles = {for (final completion in students) completion.circleId};
    return HomeMenu(
      entries: [
        if (circles.length == 1)
          (label: '', onOpen: () => openCircleProgress(context, circles.single))
        else
          // The answer names no circle, so each student leads to theirs.
          for (final completion in students)
            (
              label: labels.facts([
                labels.person(completion.student.name),
                labels.surahOf(completion.surahId),
              ]),
              onOpen: () => openCircleProgress(context, completion.circleId),
            ),
      ],
      builder: (context, open) => HomeCard(
        key: const Key('homeGoodNews'),
        icon: Icons.outlined_flag,
        title: text('خبر جيد', 'Good news'),
        says: only == null
            ? text(
                '$count ${studentCount == 2 ? 'أتمّا' : 'أتموا'} سورة هذا الأسبوع',
                '$count completed a Surah this week')
            : text(
                'إتمام سورة ${labels.surahOf(only.surahId)} هذا الأسبوع: $names',
                '$names completed ${labels.surahOf(only.surahId)} this week'),
        isTile: isTile,
        onTap: open,
        child: only == null
            ? Text(
                names,
                style: Theme.of(context).textTheme.homeNote?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant),
              )
            : null,
      ),
    );
  }
}
