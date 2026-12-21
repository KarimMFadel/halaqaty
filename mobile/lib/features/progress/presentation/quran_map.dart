import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_models.dart';
import 'package:halaqaty_mobile/features/progress/domain/surah_search.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_search_field.dart';

/// Lazily built Surah tiles that match [query].
class QuranMap extends StatelessWidget {
  const QuranMap({
    super.key,
    required this.surahs,
    required this.query,
    required this.labels,
    required this.onOpenSurah,
    required this.onClearSearch,
  });

  static const _gap = 8.0;

  final List<SurahProgress> surahs;
  final String query;
  final ProgressLabels labels;
  final ValueChanged<SurahProgress> onOpenSurah;
  final VoidCallback onClearSearch;

  @override
  Widget build(BuildContext context) {
    final matches = [
      for (final surah in surahs)
        if (matchesSurah(query,
            number: surah.surahId,
            nameArabic: surah.nameArabic,
            nameTransliterated: surah.nameTransliterated))
          surah,
    ];
    if (matches.isEmpty) {
      return SliverToBoxAdapter(
        child: ProgressNoResults(
          hint: labels.text(
              'ابحث باسم السورة أو رقمها.', 'Search by Surah name or number.'),
          labels: labels,
          onClear: onClearSearch,
        ),
      );
    }
    final largeText = usesLargeText(context);
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final columns = switch (constraints.crossAxisExtent) {
          _ when largeText => 1,
          < 280 => 1,
          < 560 => 2,
          _ => 3,
        };
        return SliverList.builder(
          itemCount: (matches.length / columns).ceil(),
          itemBuilder: (context, row) =>
              _tileRow(matches.skip(row * columns).take(columns), columns),
        );
      },
    );
  }

  /// Tiles in a row share the tallest one's height, so wrapped text never
  /// clips as it would in a fixed-height grid.
  Widget _tileRow(Iterable<SurahProgress> tiles, int columns) => Padding(
        padding: const EdgeInsets.only(bottom: _gap),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: _gap,
            children: [
              for (final surah in tiles)
                Expanded(
                  child: _SurahTile(
                    key: Key('surahTile-${surah.surahId}'),
                    surah: surah,
                    labels: labels,
                    onTap: () => onOpenSurah(surah),
                  ),
                ),
              for (var empty = tiles.length; empty < columns; empty++)
                const Spacer(),
            ],
          ),
        ),
      );
}

class _SurahTile extends StatelessWidget {
  const _SurahTile({
    super.key,
    required this.surah,
    required this.labels,
    required this.onTap,
  });

  final SurahProgress surah;
  final ProgressLabels labels;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = labels.surahStatus(surah.status);
    final revision = surah.lastRevision;
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: ProgressCard(
          onTap: onTap,
          margin: EdgeInsets.zero,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 72),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 4,
              children: [
                Text(
                  '${surah.surahId}. '
                  '${labels.surah(surah.nameArabic, surah.nameTransliterated)}',
                  style: theme.textTheme.titleSmall,
                ),
                Row(
                  spacing: 4,
                  children: [
                    Icon(status.icon,
                        size: 16,
                        applyTextScaling: true,
                        color: theme.colorScheme.onSurfaceVariant),
                    Flexible(
                      child: ProgressNote(labels.facts([
                        status.label,
                        labels.percent(surah.coveragePercent),
                        if (surah.hasOnlyTests)
                          labels.text('اختبار فقط', 'Test only'),
                      ])),
                    ),
                  ],
                ),
                if (surah.isStale && revision != null)
                  ProgressNote(labels.lastRevision(revision)),
                CoverageBar(percent: surah.coveragePercent),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
