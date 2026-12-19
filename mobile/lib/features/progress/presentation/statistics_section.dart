import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/localized_dates.dart';
import 'package:halaqaty_mobile/features/attendance/data/attendance_api_client.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/attendance_screen.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_models.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_statistics.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';

/// Rates, attendance counts, and recited Ayahs of last week or this month.
class StatisticsSection extends ConsumerWidget {
  const StatisticsSection({
    super.key,
    required this.scope,
    required this.period,
    required this.onPeriodChanged,
    required this.endsWithAccess,
    required this.labels,
  });

  final ProgressScope scope;
  final StatisticsPeriod period;
  final ValueChanged<StatisticsPeriod> onPeriodChanged;

  /// True for former staff, whose periods end in the past.
  final bool endsWithAccess;
  final ProgressLabels labels;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = statisticsProvider(scope);
    return ProgressLoadSliver(
      key: ValueKey(provider),
      state: ref.watch(provider),
      labels: labels,
      onRetry: ref.read(provider.notifier).load,
      builder: (pages) {
        final periods = pages.single;
        final shown = switch (period) {
          StatisticsPeriod.lastWeek => periods.lastWeek,
          StatisticsPeriod.thisMonth => periods.thisMonth,
        };
        final names = _periodNames(periods);
        return SliverList.list(children: [
          ProgressSegments(
            name: labels.text('الفترة', 'Period'),
            keyPrefix: 'statisticsPeriod',
            labels: names,
            selected: period,
            onSelected: onPeriodChanged,
          ),
          const SizedBox(height: 6),
          ProgressNote(labels.dayRange(shown.days)),
          const SizedBox(height: 8),
          _RateCards(statistics: shown, labels: labels),
          _AttendanceCounts(statistics: shown, labels: labels),
          _RecitedAyahs(periods: periods, names: names, labels: labels),
        ]);
      },
    );
  }

  Map<StatisticsPeriod, String> _periodNames(StatisticsPeriods periods) =>
      endsWithAccess
          ? {
              StatisticsPeriod.lastWeek:
                  labels.text('آخر أسبوع كامل', 'Last full week'),
              StatisticsPeriod.thisMonth: localizedMonthName(
                  periods.thisMonth.days.to.month, labels.rtl),
            }
          : {
              StatisticsPeriod.lastWeek:
                  labels.text('الأسبوع الماضي', 'Last week'),
              StatisticsPeriod.thisMonth:
                  labels.text('هذا الشهر', 'This month'),
            };
}

class _RateCards extends StatelessWidget {
  const _RateCards({required this.statistics, required this.labels});

  final ProgressStatistics statistics;
  final ProgressLabels labels;

  @override
  Widget build(BuildContext context) {
    final cards = [
      _card(context, labels.text('نسبة الحضور', 'Attendance rate'),
          statistics.attendance),
      _card(context, labels.text('نسبة التسميع', 'Practice rate'),
          statistics.practice),
    ];
    if (usesLargeText(context)) {
      return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: cards);
    }
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [for (final card in cards) Expanded(child: card)],
      ),
    );
  }

  Widget _card(BuildContext context, String name, ProgressRate rate) {
    final theme = Theme.of(context);
    return MergeSemantics(
      child: ProgressCard(
        margin: const EdgeInsets.only(bottom: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ProgressNote(name),
            Text(
              labels.rate(rate),
              style: rate.percent == null
                  ? theme.textTheme.titleMedium
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant)
                  : theme.textTheme.headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w700),
            ),
            ProgressNote(labels.rateSessions(rate)),
          ],
        ),
      ),
    );
  }
}

class _AttendanceCounts extends StatelessWidget {
  const _AttendanceCounts({required this.statistics, required this.labels});

  final ProgressStatistics statistics;
  final ProgressLabels labels;

  @override
  Widget build(BuildContext context) {
    final notInRate = statistics.excusedWithoutRecitation;
    final excused = statistics.excusedWithRecitation + notInRate;
    return ProgressCard(
      margin: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 4,
        children: [
          ProgressFigures({
            for (final (status, count) in [
              (AttendanceStatus.present, statistics.present),
              (AttendanceStatus.late, statistics.late),
              (AttendanceStatus.excused, excused),
              (AttendanceStatus.absent, statistics.absent),
            ])
              attendanceStatusLabel(status, labels.rtl): count,
          }),
          if (notInRate > 0)
            ProgressNote(labels.text('بعذر دون تلاوة، خارج النسبة: $notInRate',
                'Excused, not in the rate: $notInRate')),
        ],
      ),
    );
  }
}

class _RecitedAyahs extends StatelessWidget {
  const _RecitedAyahs({
    required this.periods,
    required this.names,
    required this.labels,
  });

  final StatisticsPeriods periods;
  final Map<StatisticsPeriod, String> names;
  final ProgressLabels labels;

  @override
  Widget build(BuildContext context) => ProgressCard(
        margin: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 4,
          children: [
            Text(labels.text('الآيات المسموعة', 'Recited Ayahs'),
                style: Theme.of(context).textTheme.titleSmall),
            ProgressFigures({
              names[StatisticsPeriod.lastWeek]!: periods.lastWeek.recitedAyahs,
              names[StatisticsPeriod.thisMonth]!:
                  periods.thisMonth.recitedAyahs,
            }),
            ProgressNote(labels.text('تشمل التكرار، وليست التغطية.',
                'Includes repeats; not coverage.')),
          ],
        ),
      );
}

/// Named counts side by side, or one per line at large text sizes.
class ProgressFigures extends StatelessWidget {
  const ProgressFigures(this.figures, {super.key});

  final Map<String, int> figures;

  @override
  Widget build(BuildContext context) {
    final items = [
      for (final MapEntry(key: name, value: count) in figures.entries)
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$count', style: Theme.of(context).textTheme.titleMedium),
              ProgressNote(name),
            ],
          ),
        ),
    ];
    return usesLargeText(context)
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: items,
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [for (final item in items) Expanded(child: item)],
          );
  }
}
