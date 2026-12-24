import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';
import 'package:halaqaty_mobile/features/progress/domain/quran_divisions.dart';
import 'package:halaqaty_mobile/features/progress/domain/surah_search.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/floating_menu_field.dart';

/// Chooses a whole Juz, Hizb, or Rub' from one menu.
class DivisionRangeField extends ConsumerWidget {
  const DivisionRangeField({
    super.key,
    required this.menuKey,
    required this.level,
    required this.range,
    required this.onSelected,
  });

  final GlobalKey<FloatingMenuFieldState> menuKey;
  final DivisionLevel level;
  final RecitationRange? range;
  final ValueChanged<RecitationRange> onSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final labels = watchMyProgressLabels(context, ref);
    final loaded = ref.watch(quranDivisionsProvider);
    final divisions = [
      for (final content in loaded.pages) ...content.at(level),
    ];
    final selected = divisions.indexWhere((it) => it.range == range);
    String nameAt(int index) => labels.division(
        level, divisions[index].number, divisions[index].nameArabic);

    return FloatingMenuField(
      key: menuKey,
      label: labels.divisionLevel(level),
      value: selected < 0
          ? labels.text('اختر من القائمة', 'Choose from the list')
          : nameAt(selected),
      itemCount: divisions.length,
      selectedIndex: selected < 0 ? null : selected,
      choiceAt: (index) => (
        title: nameAt(index),
        detail: divisions[index].range.text(rtl: labels.rtl),
      ),
      isDetailBelow: true,
      searchLabel: labels.text('ابحث بالرقم', 'Search by number'),
      matches: (query, index) => matchesNumber(query, divisions[index].number),
      onSelected: (index) => onSelected(divisions[index].range),
      unavailable: loaded.pages.isNotEmpty
          ? null
          : Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  CustomScrollView(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    slivers: [
                      ProgressLoadSliver(
                        key: const ValueKey('roundDivisions'),
                        words: const (
                          ar: 'جارٍ تحميل القائمة...',
                          en: 'Loading the list...'
                        ),
                        state: loaded,
                        labels: labels,
                        onRetry: ref.read(quranDivisionsProvider.notifier).load,
                        builder: (_) => const SliverToBoxAdapter(),
                      ),
                    ],
                  ),
                  if (loaded.failure != null)
                    ProgressNote(labels.text('يمكنك اختيار السورة والآيات.',
                        'You can choose the Surah and Ayahs.')),
                ],
              ),
            ),
    );
  }
}
