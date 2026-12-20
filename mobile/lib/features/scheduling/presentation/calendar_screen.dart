import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/core/localized_dates.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/session_card.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/student_excuse_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_detail_screen.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';
import 'package:halaqaty_mobile/features/scheduling/application/calendar_controller.dart';
import 'package:halaqaty_mobile/features/scheduling/data/calendar_api_client.dart';
import 'package:halaqaty_mobile/features/scheduling/presentation/overlap_warning.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_presence.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_screen.dart';

class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({super.key});

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(
        () => ref.read(calendarControllerProvider.notifier).load());
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(calendarControllerProvider);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final controller = ref.read(calendarControllerProvider.notifier);
    final month = state.month;
    final title = month == null ? '' : _monthLabel(month, rtl);

    final months = [
      IconButton(
        tooltip: rtl ? 'الشهر السابق' : 'Previous month',
        onPressed: state.status == CalendarStatus.loading
            ? null
            : controller.previousMonth,
        icon: const Icon(Icons.chevron_left),
      ),
      Flexible(
        child: Text(title,
            key: const Key('calendarMonthTitle'), textAlign: TextAlign.center),
      ),
      IconButton(
        tooltip: rtl ? 'الشهر التالي' : 'Next month',
        onPressed: state.status == CalendarStatus.loading
            ? null
            : controller.nextMonth,
        icon: const Icon(Icons.chevron_right),
      ),
    ];
    // Beside the title, the month does not fit a narrow screen in large text.
    final hasOwnRow = usesLargeText(context);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Text(rtl ? 'التقويم' : 'Calendar'),
        actions: hasOwnRow ? null : months,
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (hasOwnRow)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: months,
              ),
            Expanded(child: _body(state, rtl, controller.timezone)),
          ],
        ),
      ),
    );
  }

  Widget _body(CalendarState state, bool rtl, String timezone) {
    if (state.status == CalendarStatus.loading && state.items.isEmpty) {
      return const HalaqatyLoading();
    }
    if (state.status == CalendarStatus.error && state.items.isEmpty) {
      return _LoadError(rtl: rtl, onRetry: _reload);
    }
    return ListView(
      key: const Key('calendarItems'),
      padding: const EdgeInsets.all(16),
      children: [
        CalendarOverlapWarnings(
          warnings: state.warnings,
          rtl: rtl,
          timezone: timezone,
        ),
        if (state.status == CalendarStatus.error)
          _RefreshErrorBanner(rtl: rtl, onRetry: _reload),
        ...state.items.map((item) => _CalendarItemCard(
              item: item,
              rtl: rtl,
              timezone: timezone,
              onOpen: () => _openSession(item),
              onOpenExcuse: () => _openExcuse(item),
            )),
        if (state.items.isEmpty)
          EmptyStateCard(
            key: const Key('calendarEmpty'),
            title: rtl ? 'لا توجد جلسات هذا الشهر' : 'No sessions this month',
            hint: rtl ? 'ستظهر الجلسات هنا' : 'Your sessions will appear here',
          ),
      ],
    );
  }

  Future<void> _reload() =>
      ref.read(calendarControllerProvider.notifier).load();

  /// Opens the live room, or the circle page when the session is not live.
  Future<void> _openSession(CalendarItem item) async {
    final sessionId = item.state == 'active' ? item.sessionId : null;
    if (sessionId == null) {
      await _push(CircleDetailScreen(circleId: item.circleId));
      return;
    }
    if (ref.read(isInLiveRoomProvider)()) {
      // A second room would fight the open one over the audio.
      final rtl = Directionality.of(context) == TextDirection.rtl;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          key: const Key('calendarAlreadyInRoom'),
          content: Text(rtl
              ? 'أنت في جلسة مباشرة. اخرج منها أولًا.'
              : 'You are in a live session. Leave it first.'),
        ));
      return;
    }
    await _push(SessionRoomScreen(
      sessionId: sessionId,
      canCorrectAttendance:
          item.viewerRole == 'teacher' || item.viewerRole == 'supervisor',
    ));
  }

  Future<void> _openExcuse(CalendarItem item) => _push(
        StudentExcuseScreen.session(
          occurrence: (
            circleId: item.circleId,
            sessionId: item.sessionId,
            scheduleId: item.scheduleId,
            originalLocalDate: item.originalLocalDate,
          ),
          session: (circleName: item.circleName, startsAt: item.startsAt),
        ),
      );

  /// Opens [screen], then shows what may have changed there.
  Future<void> _push(Widget screen) async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => screen));
    if (mounted) await _reload();
  }
}

class _CalendarItemCard extends StatelessWidget {
  const _CalendarItemCard({
    required this.item,
    required this.rtl,
    required this.timezone,
    required this.onOpen,
    required this.onOpenExcuse,
  });

  final CalendarItem item;
  final bool rtl;
  final String timezone;
  final VoidCallback onOpen;
  final VoidCallback onOpenExcuse;

  @override
  Widget build(BuildContext context) {
    final start = calendarTimeInZone(item.startsAt, timezone);
    final end = calendarTimeInZone(item.endsAt, timezone);
    final labels = ProgressLabels(rtl: rtl, timezone: timezone);
    // Word joiners keep the two times on one line.
    final date = labels.facts([
      _dateLabel(start),
      '${_time(start)}\u2060–\u2060${_time(end)}',
    ]);
    // A completed session does not say here whether the student attended, so
    // their attendance record offers that excuse instead.
    final canSend = item.state == 'scheduled' || item.state == 'active';
    final hasEntry =
        item.viewerRole == 'student' && (item.excuse != null || canSend);
    return SessionCard(
      key: Key('calendarItem-${item.occurrenceKey}'),
      icon: Icons.groups_outlined,
      circle: Text(
        item.circleName,
        semanticsLabel: labels.text(
            'الحلقة: ${item.circleName}', 'Circle: ${item.circleName}'),
        style: Theme.of(context).textTheme.titleMedium,
      ),
      status: Text(_stateLabel()),
      date: date,
      details: [
        Text(item.title),
        ProgressNote(labels.text('مخطط حسب ${item.planningTimezone}',
            'Planned in ${item.planningTimezone}')),
      ],
      entry: hasEntry
          ? ExcuseEntry(
              key: Key('excuseEntry-${item.occurrenceKey}'),
              excuse: item.excuse,
              session: labels.facts([item.circleName, date]),
              labels: labels,
              onOpen: onOpenExcuse,
            )
          : null,
      onTap: onOpen,
    );
  }

  String _time(DateTime value) =>
      '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';

  String _dateLabel(DateTime value) => rtl
      ? '${value.day}/${value.month}/${value.year}'
      : '${value.month.toString().padLeft(2, '0')}/${value.day.toString().padLeft(2, '0')}/${value.year}';

  String _stateLabel() => switch (item.state) {
        'active' => rtl ? 'مباشرة' : 'Live',
        'completed' => rtl ? 'مكتملة' : 'Completed',
        'cancelled' => rtl ? 'ملغاة' : 'Cancelled',
        _ => rtl ? 'مجدولة' : 'Scheduled',
      };
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.rtl, required this.onRetry});

  final bool rtl;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(rtl
                  ? 'تعذر تحميل التقويم. تحقق من اتصالك وحاول مرة أخرى.'
                  : 'Could not load the calendar. Check your connection and try again.'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: Text(rtl ? 'حاول مرة أخرى' : 'Try again'),
            ),
          ],
        ),
      );
}

class _RefreshErrorBanner extends StatelessWidget {
  const _RefreshErrorBanner({required this.rtl, required this.onRetry});

  final bool rtl;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Card(
        child: ListTile(
          leading: const Icon(Icons.sync_problem),
          title: Text(rtl
              ? 'تعذر تحديث التقويم — تظهر آخر البيانات المحمّلة'
              : 'Could not refresh — showing last loaded data'),
          trailing: IconButton(
            tooltip: rtl ? 'تحديث' : 'Refresh',
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
          ),
        ),
      );
}

String _monthLabel(DateTime month, bool rtl) =>
    '${localizedMonthName(month.month, rtl)} ${month.year}';
