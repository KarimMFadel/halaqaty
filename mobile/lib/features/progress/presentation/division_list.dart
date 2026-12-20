import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/features/progress/domain/quran_divisions.dart';
import 'package:halaqaty_mobile/features/progress/domain/surah_search.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_search_field.dart';

/// Lazily built coverage rows of the divisions whose number matches [query].
/// A row opens nothing, so it does not look like a button.
class DivisionList extends StatelessWidget {
  const DivisionList({
    super.key,
    required this.level,
    required this.divisions,
    required this.query,
    required this.labels,
    required this.onClearSearch,
  });

  final DivisionLevel level;
  final List<DivisionCoverage> divisions;
  final String query;
  final ProgressLabels labels;
  final VoidCallback onClearSearch;

  @override
  Widget build(BuildContext context) {
    final matches = [
      for (final division in divisions)
        if (matchesNumber(query, division.number)) division,
    ];
    if (matches.isEmpty) {
      return SliverToBoxAdapter(
        child: DivisionNoResults(labels: labels, onClear: onClearSearch),
      );
    }
    return SliverList.builder(
      itemCount: matches.length,
      itemBuilder: (context, index) => _row(context, matches[index]),
    );
  }

  Widget _row(BuildContext context, DivisionCoverage division) =>
      MergeSemantics(
        key: Key('division-${division.number}'),
        child: ProgressCard(
          margin: const EdgeInsets.only(bottom: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 4,
            children: [
              Text(
                labels.division(level, division.number, division.nameArabic),
                style: Theme.of(context).textTheme.titleSmall,
              ),
              ProgressNote(labels.coverage(
                covered: division.coveredAyahs,
                total: division.ayahCount,
                percent: division.coveragePercent,
              )),
              CoverageBar(percent: division.coveragePercent),
            ],
          ),
        ),
      );
}

/// Says that no division has the searched number.
class DivisionNoResults extends StatelessWidget {
  const DivisionNoResults(
      {super.key, required this.labels, required this.onClear});

  final ProgressLabels labels;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) => ProgressNoResults(
        hint: labels.text('ابحث بالرقم.', 'Search by number.'),
        labels: labels,
        onClear: onClear,
      );
}
