import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/core/session_title.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/core/localized_dates.dart';
import 'package:halaqaty_mobile/core/server_value.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/session_card.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/student_excuse_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_detail_screen.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';
import 'package:halaqaty_mobile/features/scheduling/application/calendar_controller.dart';
import 'package:halaqaty_mobile/features/scheduling/data/calendar_api_client.dart';
import 'package:halaqaty_mobile/features/scheduling/presentation/calendar_day_picker.dart';
import 'package:halaqaty_mobile/features/scheduling/presentation/one_off_actions.dart';
import 'package:halaqaty_mobile/features/scheduling/presentation/overlap_warning.dart';
import 'package:halaqaty_mobile/features/scheduling/presentation/time_zone_field.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_presence.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_screen.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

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
            Expanded(child: _body(state, rtl, controller)),
          ],
        ),
      ),
    );
  }

  Widget _body(CalendarState state, bool rtl, CalendarController controller) {
    final timezone = controller.timezone;
    final isLoading =
        state.status == CalendarStatus.loading && state.items.isEmpty;
    if (state.status == CalendarStatus.error && state.items.isEmpty) {
      return _LoadError(rtl: rtl, onRetry: _reload);
    }
    final month = state.month;
    // A session belongs to the day it starts on.
    int? dayOf(CalendarItem item) {
      final start = calendarTimeInZone(item.startsAt, timezone);
      return start.year == month?.year && start.month == month?.month
          ? start.day
          : null;
    }

    final counts = <int, int>{};
    for (final day in state.items.map(dayOf).nonNulls) {
      counts[day] = (counts[day] ?? 0) + 1;
    }
    // A refresh may have removed every session of the chosen day.
    final selectedDay =
        counts.containsKey(state.selectedDay) ? state.selectedDay : null;
    final items = selectedDay == null
        ? state.items
        : state.items.where((item) => dayOf(item) == selectedDay);
    return ListView(
      key: const Key('calendarItems'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 16),
      children: [
        if (month != null)
          CalendarDayPicker(
            month: month,
            today: controller.today,
            sessionCounts: counts,
            selectedDay: selectedDay,
            onSelected: controller.selectDay,
          ),
        const SizedBox(height: 16),
        if (isLoading)
          const HalaqatyLoading(words: (
            ar: 'جارٍ تحميل التقويم...',
            en: 'Loading the calendar...'
          ), offersWayBack: false)
        else
          for (final child in [
            CalendarOverlapWarnings(
              warnings: state.warnings,
              rtl: rtl,
              timezone: timezone,
            ),
            if (state.status == CalendarStatus.error)
              _RefreshErrorBanner(rtl: rtl, onRetry: _reload),
            if (month != null && selectedDay != null)
              _DayHeader(
                date: DateTime(month.year, month.month, selectedDay),
                rtl: rtl,
                onShowMonth: () => controller.selectDay(null),
              ),
            ...items.map((item) => _CalendarItemCard(
                  item: item,
                  rtl: rtl,
                  timezone: timezone,
                  onOpen: () => _openSession(item),
                  onOpenExcuse: () => _openExcuse(item),
                  onChanged: _reload,
                  canStart: controller.canStartOccurrence(item),
                  isStarting: state.startingKey == item.occurrenceKey,
                  onStart: state.startingKey == null
                      ? () => _startOccurrence(item)
                      : null,
                )),
            if (state.items.isEmpty) _EmptyMonth(rtl: rtl),
          ])
            // The grid above needs the room of a wider row.
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: child,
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
      _showAlreadyInRoom();
      return;
    }
    await openSessionRoom(
      context,
      SessionRoomScreen(
        sessionId: sessionId,
        circleId: item.circleId,
        circleName: item.circleName,
        canCorrectAttendance:
            item.viewerRole == 'teacher' || item.viewerRole == 'supervisor',
      ),
    );
    if (mounted) await _reload();
  }

  /// Starts a planned session, then enters its room as its manager
  /// (FR-007, US2 scenario 3).
  Future<void> _startOccurrence(CalendarItem item) async {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    if (ref.read(isInLiveRoomProvider)()) {
      _showAlreadyInRoom();
      return;
    }
    final result = await ref
        .read(calendarControllerProvider.notifier)
        .startOccurrence(item);
    if (!mounted) return;
    final sessionId = result.sessionId;
    if (sessionId == null) {
      if (result.failure case final failure?) {
        _showMessage(
            const Key('calendarStartFailed'), _startFailureCopy(failure, rtl));
        await _reload();
      }
      return;
    }
    // The session is live now; entering does not wait for another tap.
    unawaited(ref.read(sessionRoomControllerProvider(sessionId).notifier).start(
          sessionId,
        ));
    await openSessionRoom(
      context,
      SessionRoomScreen(
        sessionId: sessionId,
        circleId: item.circleId,
        circleName: item.circleName,
        canStart: true,
        canCorrectAttendance: true,
      ),
    );
    if (mounted) await _reload();
  }

  /// A second room would fight the open one over the audio.
  void _showAlreadyInRoom() {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    _showMessage(
        const Key('calendarAlreadyInRoom'),
        rtl
            ? 'أنت في جلسة مباشرة. اخرج منها أولًا.'
            : 'You are in a live session. Leave it first.');
  }

  void _showMessage(Key key, String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(key: key, content: Text(message)));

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
    required this.onChanged,
    required this.canStart,
    required this.isStarting,
    required this.onStart,
  });

  final CalendarItem item;
  final bool rtl;
  final String timezone;
  final VoidCallback onOpen;
  final VoidCallback onOpenExcuse;

  /// Reloads the month after staff edit or cancel a one-off session.
  final VoidCallback onChanged;

  /// Staff may start this planned session now.
  final bool canStart;
  final bool isStarting;

  /// Null while another start is sent.
  final VoidCallback? onStart;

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
        Text(localizedSessionTitle(item.title,
            rtl: Directionality.of(context) == TextDirection.rtl)),
        ProgressNote(labels.text(
            'مخطط بتوقيت ${timeZoneCity(item.planningTimezone, true)}',
            'Planned in ${timeZoneCity(item.planningTimezone, false)} time')),
      ],
      entry: hasEntry
          ? ExcuseEntry(
              key: Key('excuseEntry-${item.occurrenceKey}'),
              excuse: item.excuse,
              session: labels.facts([item.circleName, date]),
              labels: labels,
              onOpen: onOpenExcuse,
            )
          : canStart || OneOffActions.applies(item)
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (OneOffActions.applies(item))
                      OneOffActions(item: item, rtl: rtl, onChanged: onChanged),
                    if (canStart)
                      FilledButton.icon(
                        key: Key('calendarStart-${item.occurrenceKey}'),
                        onPressed: onStart,
                        icon: isStarting
                            ? const SizedBox.square(
                                dimension: 18,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.play_arrow),
                        label:
                            Text(rtl ? SessionUiLabels.start : 'Start session'),
                      ),
                  ],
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
        'scheduled' => rtl ? 'مجدولة' : 'Scheduled',
        _ => unknownValueLabel(rtl),
      };
}

class _DayHeader extends StatelessWidget {
  const _DayHeader({
    required this.date,
    required this.rtl,
    required this.onShowMonth,
  });

  final DateTime date;
  final bool rtl;
  final VoidCallback onShowMonth;

  @override
  Widget build(BuildContext context) {
    final day = localizedDayMonth(date, rtl);
    return Semantics(
      header: true,
      child: SectionHeader(
        title: rtl ? 'جلسات $day' : 'Sessions on $day',
        action: TextButton(
          onPressed: onShowMonth,
          child: Text(rtl ? 'عرض كل الشهر' : 'Show whole month'),
        ),
      ),
    );
  }
}

class _EmptyMonth extends StatelessWidget {
  const _EmptyMonth({required this.rtl});

  final bool rtl;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          EmptyStateCard(
            key: const Key('calendarEmpty'),
            title: rtl ? 'لا توجد جلسات هذا الشهر' : 'No sessions this month',
            hint: rtl
                ? 'يضيف المعلم أو المشرف الجلسات من صفحة الحلقة، ثم «المواعيد».'
                : 'A teacher or supervisor adds sessions from the circle page, under Schedule.',
          ),
          OutlinedButton(
            key: const Key('calendarGoToCircles'),
            onPressed: () => context.go('/circles'),
            child: Text(rtl ? 'الذهاب إلى الحلقات' : 'Go to circles'),
          ),
        ],
      );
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

String _startFailureCopy(CalendarFailure failure, bool rtl) =>
    switch (failure) {
      CalendarFailure.conflict => rtl
          ? 'لا يمكن بدء هذه الجلسة الآن. ربما أُلغيت أو انتهت.'
          : 'This session can no longer be started. It may have been cancelled or ended.',
      CalendarFailure.tooEarly => rtl
          ? 'لم يحن موعد هذه الجلسة بعد. ابدأها عند وقتها.'
          : 'This session has not reached its start time yet. Start it when it is due.',
      CalendarFailure.permission => rtl
          ? 'لا يمكنك بدء جلسات هذه الحلقة.'
          : 'You cannot start sessions in this circle.',
      CalendarFailure.network => rtl
          ? 'تعذر بدء الجلسة. تحقق من اتصالك وحاول مرة أخرى.'
          : 'Could not start the session. Check your connection and try again.',
      CalendarFailure.unknown => rtl
          ? 'تعذر بدء الجلسة. حاول مرة أخرى.'
          : 'Could not start the session. Try again.',
    };

String _monthLabel(DateTime month, bool rtl) =>
    '${localizedMonthName(month.month, rtl)} ${month.year}';
