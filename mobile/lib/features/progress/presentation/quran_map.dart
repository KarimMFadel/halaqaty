import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_models.dart';
import 'package:halaqaty_mobile/features/progress/domain/surah_search.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';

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
        child: ProgressMessage(
          title: labels.text('لا توجد نتائج لهذا البحث', 'No results'),
          hint: labels.text(
              'ابحث باسم السورة أو رقمها.', 'Search by Surah name or number.'),
          action: OutlinedButton(
            onPressed: onClearSearch,
            child: Text(labels.text('مسح البحث', 'Clear search')),
          ),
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

/// Search field that keeps its text in step with [query].
class SurahSearchField extends StatefulWidget {
  const SurahSearchField({
    super.key,
    required this.query,
    required this.labels,
    required this.onChanged,
  });

  final String query;
  final ProgressLabels labels;
  final ValueChanged<String> onChanged;

  @override
  State<SurahSearchField> createState() => _SurahSearchFieldState();
}

class _SurahSearchFieldState extends State<SurahSearchField> {
  late final _text = TextEditingController(text: widget.query);

  @override
  void didUpdateWidget(SurahSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.query != _text.text) _text.text = widget.query;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 4,
          children: [
            // Above the field, so large text wraps instead of being cut.
            ProgressNote(widget.labels.text(
                'ابحث باسم السورة أو رقمها', 'Search by Surah name or number')),
            TextField(
              key: const Key('surahSearch'),
              controller: _text,
              onChanged: widget.onChanged,
              // A focused field scrolls itself back into view on Back from a
              // Surah, which would lose the student's place in the map.
              onTapOutside: (_) =>
                  FocusManager.instance.primaryFocus?.unfocus(),
              autocorrect: false,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search)),
            ),
          ],
        ),
      );
}
