import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';
import 'package:halaqaty_mobile/features/progress/domain/quran_divisions.dart';
import 'package:halaqaty_mobile/features/progress/domain/surah_search.dart';
import 'package:halaqaty_mobile/features/progress/presentation/division_list.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_search_field.dart';

/// Asks for one Surah's range inside a Juz, Hizb, or Rub'. Returns null when
/// the teacher closes it, for example to type the range instead.
Future<SurahRange?> pickDivisionRange(BuildContext context) =>
    showDialog<SurahRange>(
      context: context,
      builder: (_) => const _DivisionRangePicker(),
    );

final _pickerFilterProvider =
    StateProvider.autoDispose<({DivisionLevel level, String query})>(
        (ref) => (level: DivisionLevel.juz, query: ''));

class _DivisionRangePicker extends ConsumerWidget {
  const _DivisionRangePicker();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final labels = watchMyProgressLabels(context, ref);
    final (:level, :query) = ref.watch(_pickerFilterProvider);
    final filter = ref.read(_pickerFilterProvider.notifier);
    final divisions = ref.watch(quranDivisionsProvider);
    void search(String query) => filter.state = (level: level, query: query);

    return AlertDialog(
      key: const Key('divisionPicker'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      title: Text(labels.text('اختيار النطاق', 'Choose a range')),
      content: SizedBox(
        width: double.maxFinite,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  ProgressSegments(
                    name: labels.text('تقسيم المصحف', 'Mushaf division'),
                    keyPrefix: 'pickerLevel',
                    labels: {
                      for (final level in DivisionLevel.values)
                        level: labels.divisionLevel(level),
                    },
                    selected: level,
                    onSelected: (level) =>
                        filter.state = (level: level, query: ''),
                    largeTextColumns: 2,
                  ),
                  ProgressSearchField(
                    fieldKey: const Key('pickerSearch'),
                    label: labels.text('ابحث بالرقم', 'Search by number'),
                    query: query,
                    onChanged: search,
                    keyboardType: TextInputType.number,
                  ),
                  if (divisions.failure != null)
                    ProgressNote(labels.text(
                        'يمكنك كتابة السورة والآيات بنفسك.',
                        'You can type the Surah and Ayahs yourself.')),
                  const SizedBox.shrink(),
                ],
              ),
            ),
            ProgressLoadSliver(
              key: const ValueKey('pickerDivisions'),
              state: divisions,
              labels: labels,
              onRetry: ref.read(quranDivisionsProvider.notifier).load,
              builder: (pages) => _DivisionChoices(
                level: level,
                divisions: [
                  for (final division in pages.single.at(level))
                    if (matchesNumber(query, division.number)) division,
                ],
                labels: labels,
                onClearSearch: () => search(''),
              ),
            ),
          ],
        ),
      ),
      actions: [
        OutlinedButton(
          key: const Key('divisionPickerClose'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(labels.text('إغلاق', 'Close')),
        ),
      ],
    );
  }
}

/// Lazily built divisions. One inside a single Surah is chosen directly; any
/// other opens its Surahs, because a round covers one Surah.
class _DivisionChoices extends StatelessWidget {
  const _DivisionChoices({
    required this.level,
    required this.divisions,
    required this.labels,
    required this.onClearSearch,
  });

  final DivisionLevel level;
  final List<QuranDivision> divisions;
  final ProgressLabels labels;
  final VoidCallback onClearSearch;

  @override
  Widget build(BuildContext context) {
    if (divisions.isEmpty) {
      return SliverToBoxAdapter(
        child: DivisionNoResults(labels: labels, onClear: onClearSearch),
      );
    }
    return SliverList.builder(
      itemCount: divisions.length,
      itemBuilder: (context, index) => _choice(context, divisions[index]),
    );
  }

  Widget _choice(BuildContext context, QuranDivision division) {
    final (:number, :nameArabic, :ranges) = division;
    final key = Key('pickDivision-$number');
    final title = Text(labels.division(level, number, nameArabic));
    if (ranges case [final range]) {
      return ListTile(
        key: key,
        title: title,
        subtitle: ProgressNote(labels.surahRange(range)),
        onTap: () => Navigator.of(context).pop(range),
      );
    }
    final first = _surahName(ranges.first);
    final last = _surahName(ranges.last);
    return ExpansionTile(
      // An open Juz does not leave the Hizb of the same number open.
      key: ValueKey((level, number)),
      title: KeyedSubtree(key: key, child: title),
      subtitle:
          ProgressNote(labels.text('من $first إلى $last', '$first to $last')),
      children: [
        for (final range in ranges)
          ListTile(
            key: Key('pickRange-${range.surahId}'),
            contentPadding:
                const EdgeInsetsDirectional.only(start: 32, end: 16),
            title: Text(labels.surahRange(range)),
            onTap: () => Navigator.of(context).pop(range),
          ),
      ],
    );
  }

  String _surahName(SurahRange range) =>
      labels.surah(range.nameArabic, range.nameTransliterated);
}
