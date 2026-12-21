import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/attendance/application/excuse_providers.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_load_controller.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_models.dart';
import 'package:halaqaty_mobile/features/progress/domain/quran_divisions.dart';
import 'package:halaqaty_mobile/features/progress/presentation/division_list.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_records.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_search_field.dart';
import 'package:halaqaty_mobile/features/progress/presentation/quran_map.dart';
import 'package:halaqaty_mobile/features/progress/presentation/statistics_section.dart';
import 'package:halaqaty_mobile/features/progress/presentation/student_frame.dart';

/// Attendance, Quran map, recitations, and statistics of one student: [student]
/// as staff see them, or the signed-in student when null.
class ProgressTabsScreen extends ConsumerStatefulWidget {
  const ProgressTabsScreen({
    super.key,
    this.student,
    required this.title,
    required this.filter,
    required this.onOpenSurah,
    required this.onOpenRecitation,
    this.mapHint,
  });

  final StaffStudent? student;
  final String title;

  /// Chooses which circles the tabs show.
  final Widget filter;
  final ValueChanged<int> onOpenSurah;
  final ValueChanged<Recitation> onOpenRecitation;
  final String? mapHint;

  @override
  ConsumerState<ProgressTabsScreen> createState() => _ProgressTabsScreenState();
}

class _ProgressTabsScreenState extends ConsumerState<ProgressTabsScreen> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = progressViewProvider(widget.student?.key);
    final view = ref.watch(provider);
    final labels = watchMyProgressLabels(context, ref);
    final controller = ref.read(provider.notifier);
    ref.listen(
      provider.select((view) => (view.tab, view.scopeOf(view.tab))),
      (_, __) {
        if (_scroll.hasClients) _scroll.jumpTo(0);
      },
    );
    // Like the tabs' data, so that a tab switch does not repeat the look-ups.
    if (widget.student == null) ref.listen(sessionExcusesProvider, (_, __) {});
    for (final tab in view.openedTabs) {
      _keepLoaded(tab, view);
    }
    return StudentFrame(
      student: widget.student,
      title: widget.title,
      labels: labels,
      scrollController: _scroll,
      tabs: ProgressTabBar<ProgressTab>(
        labels: {
          ProgressTab.attendance: labels.text('الحضور', 'Attendance'),
          ProgressTab.map: labels.text('الخريطة', 'Quran map'),
          ProgressTab.recitations: labels.text('التلاوات', 'Recitations'),
          ProgressTab.statistics: labels.text('الإحصائيات', 'Statistics'),
        },
        selected: view.tab,
        onSelected: controller.openTab,
      ),
      slivers: [
        SliverToBoxAdapter(child: widget.filter),
        ...switch (view.tab) {
          ProgressTab.attendance => [
              if (widget.student == null)
                SliverToBoxAdapter(child: SessionExcusesFailed(labels: labels)),
              _attendance(view, labels),
            ],
          ProgressTab.map => _map(view, controller, labels),
          ProgressTab.recitations => [_recitations(view, labels)],
          ProgressTab.statistics => [
              StatisticsSection(
                scope: view.scopeOf(view.tab),
                period: view.period,
                onPeriodChanged: controller.choosePeriod,
                endsWithAccess: widget.student?.watchAccessUntil(ref) != null,
                labels: labels,
              ),
            ],
        },
      ],
    );
  }

  /// Holds an opened tab's data while another tab is showing.
  void _keepLoaded(ProgressTab tab, ProgressView view) {
    final scope = view.scopeOf(tab);
    switch (tab) {
      case ProgressTab.map:
        ref.listen(quranMapProvider(scope), (_, __) {});
        if (view.mapDivision.level case final level?) {
          ref.listen(divisionCoverageProvider((scope: scope, level: level)),
              (_, __) {});
        }
      case ProgressTab.statistics:
        ref.listen(statisticsProvider(scope), (_, __) {});
      case ProgressTab.attendance || ProgressTab.recitations:
        ref.listen(sessionsProvider(_sessionsOf(tab, view)), (_, __) {});
    }
  }

  /// Staff lists cannot be limited to sessions with recitations.
  SessionsRequest _sessionsOf(ProgressTab tab, ProgressView view) => (
        scope: view.scopeOf(tab),
        practicedOnly: widget.student == null && tab == ProgressTab.recitations,
      );

  Widget _attendance(ProgressView view, ProgressLabels labels) {
    final provider =
        sessionsProvider(_sessionsOf(ProgressTab.attendance, view));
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
      rowBuilder: (session) {
        final key = Key('progressSession-${session.sessionId}');
        return widget.student == null
            ? MySessionCard(key: key, session: session, labels: labels)
            : SessionHistoryCard(key: key, session: session, labels: labels);
      },
    );
  }

  Widget _recitations(ProgressView view, ProgressLabels labels) {
    final provider =
        sessionsProvider(_sessionsOf(ProgressTab.recitations, view));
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
        onTap: () => widget.onOpenRecitation(recitation),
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

  List<Widget> _map(
    ProgressView view,
    ProgressViewController controller,
    ProgressLabels labels,
  ) =>
      [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: ProgressSegments(
              name: labels.text('تقسيم الخريطة', 'Map division'),
              keyPrefix: 'mapDivision',
              labels: {
                for (final division in MapDivision.values)
                  division: switch (division.level) {
                    null => labels.text('سورة', 'Surah'),
                    final level => labels.divisionLevel(level),
                  },
              },
              selected: view.mapDivision,
              onSelected: controller.chooseMapDivision,
              largeTextColumns: 2,
            ),
          ),
        ),
        ...switch (view.mapDivision.level) {
          null => _surahs(view, controller, labels),
          final level => _divisions(level, view, controller, labels),
        },
      ];

  List<Widget> _divisions(
    DivisionLevel level,
    ProgressView view,
    ProgressViewController controller,
    ProgressLabels labels,
  ) {
    final provider = divisionCoverageProvider(
        (scope: view.scopeOf(ProgressTab.map), level: level));
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: ProgressSearchField(
            fieldKey: const Key('divisionSearch'),
            label: labels.text('ابحث بالرقم', 'Search by number'),
            query: view.divisionQuery,
            onChanged: controller.searchDivisions,
            keyboardType: TextInputType.number,
          ),
        ),
      ),
      ProgressLoadSliver(
        key: ValueKey(provider),
        state: ref.watch(provider),
        labels: labels,
        onRetry: ref.read(provider.notifier).load,
        builder: (pages) => DivisionList(
          level: level,
          divisions: pages.single,
          query: view.divisionQuery,
          labels: labels,
          onClearSearch: () => controller.searchDivisions(''),
        ),
      ),
    ];
  }

  List<Widget> _surahs(
    ProgressView view,
    ProgressViewController controller,
    ProgressLabels labels,
  ) {
    final provider = quranMapProvider(view.scopeOf(ProgressTab.map));
    final state = ref.watch(provider);
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: ProgressSearchField(
            fieldKey: const Key('surahSearch'),
            label: labels.text(
                'ابحث باسم السورة أو رقمها', 'Search by Surah name or number'),
            query: view.surahQuery,
            onChanged: controller.searchSurahs,
          ),
        ),
      ),
      if (widget.mapHint case final hint?)
        SliverPadding(
          padding: const EdgeInsets.only(bottom: 12),
          sliver: SliverToBoxAdapter(child: ProgressNote(hint)),
        ),
      if (state.failure != null && state.pages.isNotEmpty)
        SliverToBoxAdapter(
          child: ProgressRefreshFailed(
            message: labels.text(
                'تعذر تحديث الخريطة.', 'Could not refresh the map.'),
            labels: labels,
            onRetry: ref.read(provider.notifier).reload,
          ),
        ),
      ProgressLoadSliver(
        key: ValueKey(provider),
        state: state,
        labels: labels,
        onRetry: ref.read(provider.notifier).load,
        builder: (pages) => QuranMap(
          surahs: pages.single.surahs,
          query: view.surahQuery,
          labels: labels,
          onOpenSurah: (surah) => widget.onOpenSurah(surah.surahId),
          onClearSearch: () => controller.searchSurahs(''),
        ),
      ),
    ];
  }
}
