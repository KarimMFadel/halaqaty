import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';
import 'package:halaqaty_mobile/features/progress/domain/quran_divisions.dart';
import 'package:halaqaty_mobile/features/progress/domain/surah_search.dart';
import 'package:halaqaty_mobile/features/progress/presentation/division_list.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_search_field.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room_dialog.dart';

/// Asks for a whole Juz, Hizb, or Rub'. Returns null when the teacher closes
/// it, for example to type the range instead.
Future<RecitationRange?> pickDivisionRange(
        BuildContext context, String sessionId) =>
    showDialog<RecitationRange>(
      context: context,
      builder: (_) => _DivisionRangePicker(sessionId),
    );

final _pickerFilterProvider =
    StateProvider.autoDispose<({DivisionLevel level, String query})>(
        (ref) => (level: DivisionLevel.juz, query: ''));

class _DivisionRangePicker extends ConsumerWidget {
  const _DivisionRangePicker(this.sessionId);

  final String sessionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final labels = watchMyProgressLabels(context, ref);
    final (:level, :query) = ref.watch(_pickerFilterProvider);
    final filter = ref.read(_pickerFilterProvider.notifier);
    final divisions = ref.watch(quranDivisionsProvider);
    void search(String query) => filter.state = (level: level, query: query);

    return RoomDialog(
      key: const Key('divisionPicker'),
      sessionId: sessionId,
      title: labels.text('اختيار النطاق', 'Choose a range'),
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
                onSelected: (level) => filter.state = (level: level, query: ''),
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
                ProgressNote(labels.text('يمكنك كتابة السورة والآيات بنفسك.',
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

/// Lazily built divisions, each chosen whole in one tap.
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
      itemBuilder: (context, index) {
        final (:number, :nameArabic, :range) = divisions[index];
        return ListTile(
          key: Key('pickDivision-$number'),
          title: Text(labels.division(level, number, nameArabic)),
          subtitle: ProgressNote(range.text(rtl: labels.rtl)),
          onTap: () => Navigator.of(context).pop(range),
        );
      },
    );
  }
}
