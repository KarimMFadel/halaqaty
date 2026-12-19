import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/progress/application/my_progress_controller.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_load_controller.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_models.dart';
import 'package:halaqaty_mobile/features/progress/presentation/circle_filter.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_records.dart';
import 'package:halaqaty_mobile/features/progress/presentation/quran_map.dart';

/// The signed-in student's attendance, Quran map, and recitations, with one
/// circle filter over all of them.
class MyProgressScreen extends ConsumerStatefulWidget {
  const MyProgressScreen({
    super.key,
    required this.onOpenSurah,
    required this.onOpenRecitation,
  });

  final void Function(int surahId, String? circleId) onOpenSurah;
  final void Function(String recitationId, String? circleId) onOpenRecitation;

  @override
  ConsumerState<MyProgressScreen> createState() => _MyProgressScreenState();
}

class _MyProgressScreenState extends ConsumerState<MyProgressScreen> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final view = ref.watch(myProgressControllerProvider);
    final labels = watchMyProgressLabels(context, ref);
    final controller = ref.read(myProgressControllerProvider.notifier);
    ref.listen(
      myProgressControllerProvider.select((view) => (view.tab, view.circleId)),
      (_, __) => _scroll.jumpTo(0),
    );
    for (final tab in view.openedTabs) {
      _keepLoaded(tab, view.circleId);
    }
    return ProgressScaffold(
      title: labels.text('تقدمي', 'My progress'),
      scrollController: _scroll,
      tabs: ProgressTabBar<ProgressTab>(
        labels: {
          ProgressTab.attendance: labels.text('الحضور', 'Attendance'),
          ProgressTab.map: labels.text('الخريطة', 'Quran map'),
          ProgressTab.recitations: labels.text('التلاوات', 'Recitations'),
        },
        selected: view.tab,
        onSelected: controller.openTab,
      ),
      slivers: [
        SliverToBoxAdapter(
          child: CircleFilter(
            circles: ref.watch(myCirclesProvider),
            selectedId: view.circleId,
            labels: labels,
            onChanged: controller.chooseCircle,
            onRetry: ref.read(myCirclesProvider.notifier).load,
          ),
        ),
        ...switch (view.tab) {
          ProgressTab.attendance => [_attendance(view.circleId, labels)],
          ProgressTab.map => _map(view, labels),
          ProgressTab.recitations => [_recitations(view.circleId, labels)],
        },
      ],
    );
  }

  /// Holds an opened tab's data while another tab is showing.
  void _keepLoaded(ProgressTab tab, String? circleId) {
    if (tab == ProgressTab.map) {
      ref.listen(myQuranMapProvider(circleId), (_, __) {});
    } else {
      ref.listen(mySessionsProvider(_sessionsOf(tab, circleId)), (_, __) {});
    }
  }

  MySessionsScope _sessionsOf(ProgressTab tab, String? circleId) =>
      (circleId: circleId, practicedOnly: tab == ProgressTab.recitations);

  Widget _attendance(String? circleId, ProgressLabels labels) {
    final provider =
        mySessionsProvider(_sessionsOf(ProgressTab.attendance, circleId));
    return _pagedSection(
      key: ValueKey(provider),
      state: ref.watch(provider),
      onLoad: ref.read(provider.notifier).load,
      labels: labels,
      rowsOf: (sessions) => sessions,
      empty: ProgressMessage(
        title: labels.text('لا توجد جلسات بعد', 'No sessions yet'),
        hint: labels.text('ستظهر الجلسات هنا بعد انتهائها.',
            'Sessions will appear here once they end.'),
      ),
      rowBuilder: (session) => SessionHistoryCard(
        key: Key('progressSession-${session.sessionId}'),
        session: session,
        labels: labels,
      ),
    );
  }

  Widget _recitations(String? circleId, ProgressLabels labels) {
    final provider =
        mySessionsProvider(_sessionsOf(ProgressTab.recitations, circleId));
    return _pagedSection(
      key: ValueKey(provider),
      state: ref.watch(provider),
      onLoad: ref.read(provider.notifier).load,
      labels: labels,
      rowsOf: (sessions) => sessions.expand((session) => session.recitations),
      empty: ProgressMessage(
        title: labels.text('لا توجد تلاوات في هذا الاختيار',
            'No recitations in this selection'),
        hint: labels.text('ستظهر التلاوات المكتملة هنا.',
            'Completed recitations will appear here.'),
      ),
      rowBuilder: (recitation) => RecitationRow(
        key: Key('recitation-${recitation.id}'),
        recitation: recitation,
        labels: labels,
        onTap: () => widget.onOpenRecitation(recitation.id, circleId),
      ),
    );
  }

  Widget _pagedSection<T>({
    required Key key,
    required ProgressLoadState<List<SessionHistoryItem>> state,
    required VoidCallback onLoad,
    required ProgressLabels labels,
    required Iterable<T> Function(List<SessionHistoryItem> sessions) rowsOf,
    required Widget empty,
    required Widget Function(T row) rowBuilder,
  }) =>
      ProgressLoadSliver(
        key: key,
        state: state,
        labels: labels,
        onRetry: onLoad,
        builder: (pages) {
          final rows = pages.expand(rowsOf).toList(growable: false);
          if (rows.isEmpty && !state.hasMore) {
            return SliverToBoxAdapter(child: empty);
          }
          return ProgressPagedList(
            itemCount: rows.length,
            itemBuilder: (_, index) => rowBuilder(rows[index]),
            state: state,
            onLoadMore: onLoad,
            labels: labels,
          );
        },
      );

  List<Widget> _map(MyProgressView view, ProgressLabels labels) {
    final provider = myQuranMapProvider(view.circleId);
    final search = ref.read(myProgressControllerProvider.notifier).searchSurahs;
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: SurahSearchField(
            query: view.surahQuery,
            labels: labels,
            onChanged: search,
          ),
        ),
      ),
      ProgressLoadSliver(
        key: ValueKey(provider),
        state: ref.watch(provider),
        labels: labels,
        onRetry: ref.read(provider.notifier).load,
        builder: (pages) => QuranMap(
          surahs: pages.single,
          query: view.surahQuery,
          labels: labels,
          onOpenSurah: (surah) =>
              widget.onOpenSurah(surah.surahId, view.circleId),
          onClearSearch: () => search(''),
        ),
      ),
    ];
  }
}
