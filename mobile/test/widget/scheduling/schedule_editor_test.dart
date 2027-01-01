import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_detail_screen.dart';
import 'package:halaqaty_mobile/features/scheduling/application/schedule_controller.dart';
import 'package:halaqaty_mobile/features/scheduling/data/schedule_api_client.dart';
import 'package:halaqaty_mobile/features/scheduling/presentation/schedule_editor_screen.dart';
import 'package:halaqaty_mobile/features/sessions/application/circle_sessions_controller.dart';
import 'package:halaqaty_mobile/features/sessions/data/session_api_client.dart';

import '../../helpers/floating_menu.dart';
import '../../helpers/stub_auth_notifier.dart';

class _StubScheduleController extends StateNotifier<ScheduleEditorState>
    implements ScheduleController {
  _StubScheduleController({
    ScheduleEditorState? initialState,
    bool manage = true,
  })  : _manage = manage,
        super(initialState ?? const ScheduleEditorState());

  final bool _manage;

  bool hangLoad = false;
  bool saveSucceeds = true;
  int loadCalls = 0;
  SchedulePlanInput? createdPlan;
  CircleScheduleEntry? changedSchedule;
  SchedulePlanInput? changedPlan;
  CircleScheduleEntry? stoppedSchedule;
  String? occurrenceDate;
  bool? occurrenceCancel;
  ({String? date, String? start, String? end, int? duration})? replacement;

  @override
  String get circleId => 'circle-1';

  @override
  bool get canManage => _manage;

  @override
  Future<void> load() async {
    loadCalls++;
    if (hangLoad) {
      state = state.copyWith(status: ScheduleListStatus.loading);
      return;
    }
  }

  @override
  Future<bool> createSchedule(SchedulePlanInput plan,
      {bool confirmOverlaps = false,
      List<String> confirmedWarningIDs = const []}) async {
    createdPlan = plan;
    return _finishSave();
  }

  @override
  Future<bool> changeSeries({
    required CircleScheduleEntry schedule,
    required SchedulePlanInput plan,
    bool confirmOverlaps = false,
    List<String> confirmedWarningIDs = const [],
  }) async {
    changedSchedule = schedule;
    changedPlan = plan;
    return _finishSave();
  }

  @override
  Future<bool> stopSeries({required CircleScheduleEntry schedule}) async {
    stoppedSchedule = schedule;
    return _finishSave();
  }

  @override
  Future<bool> changeOccurrence({
    required CircleScheduleEntry schedule,
    required String localDate,
    String? replacementLocalDate,
    String? replacementLocalTime,
    String? replacementEndLocalTime,
    int? durationMinutes,
    bool cancel = false,
    bool confirmOverlaps = false,
    List<String> confirmedWarningIDs = const [],
  }) async {
    occurrenceDate = localDate;
    occurrenceCancel = cancel;
    replacement = (
      date: replacementLocalDate,
      start: replacementLocalTime,
      end: replacementEndLocalTime,
      duration: durationMinutes,
    );
    return _finishSave();
  }

  Future<bool> _finishSave() async {
    if (!saveSucceeds) {
      state = state.copyWith(
        isSaving: false,
        saveError: ScheduleSaveError.network,
      );
      return false;
    }
    state = state.copyWith(isSaving: false, saveSucceeded: true);
    return true;
  }
}

/// Minimal sessions-section stub so circle detail tests need no Firebase.
class _SpyCircleSessionsController extends StateNotifier<CircleSessionsState>
    implements CircleSessionsController {
  _SpyCircleSessionsController()
      : super(const CircleSessionsState(status: CircleSessionsStatus.ready));

  @override
  String get circleId => 'circle-1';

  @override
  Future<void> load() async {}

  @override
  Future<SessionModel?> create() async => null;
}

const _scope = (circleId: 'circle-1', canManage: true);
const _viewerScope = (circleId: 'circle-1', canManage: false);

Widget _buildScreen(
  _StubScheduleController stub, {
  bool rtl = false,
  bool canManage = true,
  bool isArchived = false,
  bool dark = false,
}) {
  return ProviderScope(
    overrides: [
      scheduleControllerProvider(canManage ? _scope : _viewerScope)
          .overrideWith((_) => stub),
    ],
    child: MaterialApp(
      theme: dark ? halaqatyDarkTheme() : halaqatyLightTheme(),
      // Around the navigator, as in the app, so the sheets follow it too.
      builder: (_, child) => Directionality(
        textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
        child: child!,
      ),
      home: ScheduleEditorScreen(
        circleId: 'circle-1',
        circleName: 'Tajweed Circle',
        canManage: canManage,
        isArchived: isArchived,
      ),
    ),
  );
}

CircleScheduleEntry _entry({
  String id = 'sched-1',
  int version = 3,
  String? title,
  String? stoppedFrom,
  String anchorLocalDate = '2026-10-06',
  String start = '18:00',
  String end = '19:30',
  int duration = 90,
  String mode = 'weekday_pattern',
  String? intervalUnit,
}) =>
    CircleScheduleEntry.fromJson({
      'id': id,
      'circle_id': 'circle-1',
      'version': version,
      'stopped_from_local_date': stoppedFrom,
      'plan': {
        'mode': mode,
        'interval_unit': intervalUnit,
        'title': title,
        'anchor_local_date': anchorLocalDate,
        'local_start_time': start,
        'local_end_time': end,
        'duration_minutes': duration,
        'timezone': 'Africa/Cairo',
        'week_cadence': 2,
        'weekdays': [1, 3],
      },
    });

ScheduleEditorState _readyWith(List<CircleScheduleEntry> entries) =>
    ScheduleEditorState(status: ScheduleListStatus.ready, schedules: entries);

TextField _field(WidgetTester tester, Key key) => tester.widget<TextField>(
      find.descendant(of: find.byKey(key), matching: find.byType(TextField)),
    );

/// Opens the create form and pumps it to its final size.
Future<void> _openCreateForm(WidgetTester tester) async {
  // The form sheet is taller than the default 600px test surface; a tall
  // viewport keeps every field built and tappable without scroll timing.
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.tap(find.byKey(const Key('scheduleAddButton')));
  await tester.pumpAndSettle();
}

/// Taps the weekday chip matching tomorrow (the default anchor date).
Future<void> _selectAnchorWeekday(WidgetTester tester) async {
  final tomorrow = DateTime.now().add(const Duration(days: 1));
  final dow = tomorrow.weekday % DateTime.daysPerWeek;
  final chip = find.byKey(Key('scheduleWeekday-$dow'));
  await tester.ensureVisible(chip);
  await tester.tap(chip);
  await tester.pump();
}

void main() {
  testWidgets('dark weekday chips retain readable labels and keyboard focus',
      (tester) async {
    for (final rtl in [false, true]) {
      await tester.pumpWidget(const SizedBox.shrink());
      final stub = _StubScheduleController(initialState: _readyWith([]));
      await tester.pumpWidget(_buildScreen(stub, rtl: rtl, dark: true));
      await tester.pumpAndSettle();
      await _openCreateForm(tester);
      final chip = find.byKey(const Key('scheduleWeekday-1'));
      await tester.ensureVisible(chip);
      for (var selected in [false, true]) {
        final widget = tester.widget<FilterChip>(chip);
        if (widget.selected != selected) {
          await tester.tap(chip);
          await tester.pumpAndSettle();
        }
        final label = find.descendant(of: chip, matching: find.byType(Text));
        final context = tester.element(label.first);
        final color = DefaultTextStyle.of(context).style.color!;
        final scheme = Theme.of(context).colorScheme;
        final background =
            selected ? scheme.secondaryContainer : scheme.surface;
        final l1 = color.computeLuminance();
        final l2 = background.computeLuminance();
        final contrast =
            (l1 > l2 ? l1 + .05 : l2 + .05) / (l1 > l2 ? l2 + .05 : l1 + .05);
        expect(contrast, greaterThanOrEqualTo(4.5));
      }
      final node = Focus.of(tester.element(
          find.descendant(of: chip, matching: find.byType(Text)).first));
      node.requestFocus();
      await tester.pumpAndSettle();
      expect(node.hasFocus, isTrue);
    }
  });

  group('ScheduleEditorScreen states', () {
    testWidgets('shows branded loading while the list loads', (tester) async {
      final stub = _StubScheduleController(
        initialState: const ScheduleEditorState(),
      );
      await tester.pumpWidget(_buildScreen(stub));
      await tester.pump();

      expect(find.byType(HalaqatyLoading), findsOneWidget);
    });

    testWidgets('empty list shows the empty state with a manager hint',
        (tester) async {
      final stub = _StubScheduleController(initialState: _readyWith(const []));
      await tester.pumpWidget(_buildScreen(stub));
      await tester.pump();

      expect(find.byKey(const Key('schedulesEmpty')), findsOneWidget);
      expect(find.text('No schedule entries yet'), findsOneWidget);
      expect(
        find.text('Add the first recurring time for this circle'),
        findsOneWidget,
      );
    });

    testWidgets('load failure explains the error and retries', (tester) async {
      final stub = _StubScheduleController(
        initialState: const ScheduleEditorState(
          status: ScheduleListStatus.error,
          failure: ScheduleFailure.unknown,
        ),
      );
      await tester.pumpWidget(_buildScreen(stub));
      await tester.pump();

      expect(find.text('Could not load the schedule'), findsOneWidget);
      expect(stub.loadCalls, 1);

      await tester.tap(find.byKey(const Key('scheduleRetryButton')));
      await tester.pump();

      expect(stub.loadCalls, 2);
    });

    testWidgets('a permission failure has no retry', (tester) async {
      final stub = _StubScheduleController(
        initialState: const ScheduleEditorState(
          status: ScheduleListStatus.error,
          failure: ScheduleFailure.permission,
        ),
      );
      await tester.pumpWidget(_buildScreen(stub));
      await tester.pump();

      expect(
        find.text('You do not have access to this schedule'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('scheduleRetryButton')), findsNothing);
    });

    testWidgets(
        'offline keeps the last list with a stale label and pauses '
        'mutations', (tester) async {
      final stub = _StubScheduleController(
        initialState: ScheduleEditorState(
          status: ScheduleListStatus.error,
          failure: ScheduleFailure.network,
          schedules: [_entry()],
        ),
      );
      await tester.pumpWidget(_buildScreen(stub));
      await tester.pump();

      expect(find.byKey(const Key('scheduleStaleBanner')), findsOneWidget);
      expect(
        find.text('Could not refresh — showing the last loaded schedule'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('scheduleCard-sched-1')), findsOneWidget);
      expect(find.byKey(const Key('scheduleAddButton')), findsNothing);
      expect(find.byKey(const Key('scheduleEdit-sched-1')), findsNothing);
      expect(find.byKey(const Key('scheduleRetryButton')), findsOneWidget);
    });

    for (final rtl in [false, true]) {
      testWidgets('non-network stale schedule offers neutral retry ($rtl)',
          (tester) async {
        final stub = _StubScheduleController(
          initialState: ScheduleEditorState(
            status: ScheduleListStatus.error,
            failure: ScheduleFailure.unknown,
            schedules: [_entry()],
          ),
        );
        await tester.pumpWidget(_buildScreen(stub, rtl: rtl));
        await tester.pump();
        expect(
            find.text(rtl
                ? 'تعذر التحديث — يتم عرض آخر مواعيد محمّلة'
                : 'Could not refresh — showing the last loaded schedule'),
            findsOneWidget);
        expect(find.byKey(const Key('scheduleEdit-sched-1')), findsNothing);
        await tester.tap(find.byKey(const Key('scheduleRetryButton')));
        await tester.pump();
        expect(stub.loadCalls, 2);
      });
    }

    testWidgets(
        'a loaded entry shows title, times, zone, circle identity and '
        'a non-color cue', (tester) async {
      final stub = _StubScheduleController(
        initialState: _readyWith([
          _entry(title: 'Tajweed review'),
          _entry(id: 'sched-2', stoppedFrom: '2026-10-07'),
        ]),
      );
      await tester.pumpWidget(_buildScreen(stub));
      await tester.pump();

      expect(find.text('Tajweed review'), findsOneWidget);
      expect(find.text('18:00–19:30 · Cairo'), findsNWidgets(2));
      // Circle identity by text plus an icon cue, never color alone.
      expect(find.text('Tajweed Circle'), findsNWidgets(2));
      expect(find.byIcon(Icons.event_repeat), findsNWidgets(2));
      expect(find.text('Stopped from 2026-10-07'), findsOneWidget);
      // Untitled entries fall back to the contract default title.
      expect(find.text('Circle Session'), findsOneWidget);
    });
  });

  group('ScheduleEditorScreen RTL/LTR', () {
    testWidgets('renders English copy in LTR', (tester) async {
      final stub = _StubScheduleController(initialState: _readyWith(const []));
      await tester.pumpWidget(_buildScreen(stub));
      await tester.pump();

      expect(
        Directionality.of(tester.element(find.byType(ScheduleEditorScreen))),
        TextDirection.ltr,
      );
      expect(find.text('Circle schedule'), findsOneWidget);
      expect(find.text('Add schedule'), findsOneWidget);
    });

    testWidgets('an untouched default title is stored in one form',
        (tester) async {
      final stub = _StubScheduleController(
          initialState: _readyWith([
        _entry(title: 'Circle Session', anchorLocalDate: '2090-10-06')
      ]));
      await tester.pumpWidget(_buildScreen(stub, rtl: true));
      await tester.pump();
      await tester.tap(find.byKey(const Key('scheduleEdit-sched-1')));
      await tester.pumpAndSettle();
      final field = find.byKey(const Key('scheduleTitleField'));
      expect(find.descendant(of: field, matching: find.text('جلسة الحلقة')),
          findsOneWidget);

      await _selectAnchorWeekday(tester);
      await tester.ensureVisible(find.byKey(const Key('scheduleSubmitButton')));
      await tester.tap(find.byKey(const Key('scheduleSubmitButton')));
      await tester.pumpAndSettle();
      expect(stub.changedPlan?.title, 'Circle Session');
    });

    testWidgets('renders Arabic copy in RTL', (tester) async {
      final stub = _StubScheduleController(initialState: _readyWith(const []));
      await tester.pumpWidget(_buildScreen(stub, rtl: true));
      await tester.pump();

      expect(
        Directionality.of(tester.element(find.byType(ScheduleEditorScreen))),
        TextDirection.rtl,
      );
      expect(find.text('مواعيد الحلقة'), findsOneWidget);
      expect(find.text('إضافة موعد'), findsOneWidget);
    });
  });

  group('ScheduleEditorScreen rights', () {
    testWidgets('a viewer sees the list without any mutation affordance',
        (tester) async {
      final stub = _StubScheduleController(
        initialState: _readyWith([_entry()]),
        manage: false,
      );
      await tester.pumpWidget(_buildScreen(stub, canManage: false));
      await tester.pump();

      expect(find.byKey(const Key('scheduleCard-sched-1')), findsOneWidget);
      expect(find.byKey(const Key('scheduleAddButton')), findsNothing);
      expect(find.byKey(const Key('scheduleEdit-sched-1')), findsNothing);
      expect(find.byKey(const Key('scheduleStop-sched-1')), findsNothing);
      expect(find.byKey(const Key('scheduleOccurrence-sched-1')), findsNothing);
    });

    testWidgets('a card says on which days the plan repeats', (tester) async {
      await tester.pumpWidget(_buildScreen(_StubScheduleController(
        initialState: _readyWith([_entry()]),
      )));
      await tester.pump();

      expect(find.text('Every two weeks: Monday, Wednesday'), findsOneWidget);
    });

    testWidgets('a repeat this version does not know cannot be edited',
        (tester) async {
      await tester.pumpWidget(_buildScreen(_StubScheduleController(
        initialState: _readyWith([
          _entry(id: 'known', mode: 'interval', intervalUnit: 'week'),
          _entry(id: 'mode', mode: 'added_later'),
          _entry(id: 'unit', mode: 'interval', intervalUnit: 'added_later'),
        ]),
      )));
      await tester.pump();

      Finder button(String name) => find.byKey(Key(name), skipOffstage: false);
      expect(button('scheduleEdit-known'), findsOneWidget);
      expect(button('scheduleEdit-mode'), findsNothing);
      expect(button('scheduleEdit-unit'), findsNothing);
      expect(button('scheduleStop-mode'), findsOneWidget);
    });

    testWidgets('an archived circle is read-only even for managers',
        (tester) async {
      final stub = _StubScheduleController(
        initialState: _readyWith([_entry()]),
      );
      await tester.pumpWidget(_buildScreen(stub, isArchived: true));
      await tester.pump();

      expect(find.byKey(const Key('scheduleCard-sched-1')), findsOneWidget);
      expect(find.byKey(const Key('scheduleAddButton')), findsNothing);
      expect(find.byKey(const Key('scheduleEdit-sched-1')), findsNothing);
    });
  });

  group('ScheduleEditorScreen create form', () {
    testWidgets('weekday mode requires at least one selected day',
        (tester) async {
      final stub = _StubScheduleController(initialState: _readyWith(const []));
      await tester.pumpWidget(_buildScreen(stub));
      await tester.pump();

      await _openCreateForm(tester);
      await tester.ensureVisible(find.byKey(const Key('scheduleSubmitButton')));
      await tester.tap(find.byKey(const Key('scheduleSubmitButton')));
      await tester.pump();

      expect(find.text('Select at least one day'), findsOneWidget);
      expect(stub.createdPlan, isNull);
    });

    testWidgets(
        'creating a weekly entry sends the selected weekday payload '
        'and shows a retained success', (tester) async {
      final stub = _StubScheduleController(initialState: _readyWith(const []));
      await tester.pumpWidget(_buildScreen(stub));
      await tester.pump();

      await _openCreateForm(tester);
      await _selectAnchorWeekday(tester);
      await tester.ensureVisible(find.byKey(const Key('scheduleSubmitButton')));
      await tester.tap(find.byKey(const Key('scheduleSubmitButton')));
      await tester.pumpAndSettle();

      final plan = stub.createdPlan;
      expect(plan, isNotNull);
      expect(plan!.mode, ScheduleModes.weekdayPattern);
      expect(plan.weekCadence, 1);
      final tomorrow = DateTime.now().add(const Duration(days: 1));
      expect(plan.weekdays, [tomorrow.weekday % DateTime.daysPerWeek]);
      expect(plan.localStartTime, '18:00');
      expect(plan.localEndTime, '19:00');
      expect(plan.durationMinutes, 60);
      expect(plan.timezone, 'UTC');
      expect(plan.title, isNull);
      expect(find.byKey(const Key('scheduleSaveSuccess')), findsOneWidget);
      expect(find.text('Schedule saved'), findsOneWidget);
    });

    testWidgets('an optional title is included only when entered',
        (tester) async {
      final stub = _StubScheduleController(initialState: _readyWith(const []));
      await tester.pumpWidget(_buildScreen(stub));
      await tester.pump();

      await _openCreateForm(tester);
      await tester.enterText(
        find.byKey(const Key('scheduleTitleField')),
        'Tafsir night',
      );
      await _selectAnchorWeekday(tester);
      await tester.ensureVisible(find.byKey(const Key('scheduleSubmitButton')));
      await tester.tap(find.byKey(const Key('scheduleSubmitButton')));
      await tester.pumpAndSettle();

      expect(stub.createdPlan?.title, 'Tafsir night');
    });

    testWidgets('interval mode validates the count and sends day intervals',
        (tester) async {
      final stub = _StubScheduleController(initialState: _readyWith(const []));
      await tester.pumpWidget(_buildScreen(stub));
      await tester.pump();

      await _openCreateForm(tester);
      await tester.tap(find.text('Interval'));
      await tester.pump();
      expect(
          find.byKey(const Key('scheduleIntervalCountField')), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('scheduleIntervalCountField')),
        '0',
      );
      await tester.ensureVisible(find.byKey(const Key('scheduleSubmitButton')));
      await tester.tap(find.byKey(const Key('scheduleSubmitButton')));
      await tester.pump();

      expect(find.text('Enter a positive whole number'), findsOneWidget);
      expect(stub.createdPlan, isNull);

      await tester.enterText(
        find.byKey(const Key('scheduleIntervalCountField')),
        '3',
      );
      await tester.ensureVisible(find.byKey(const Key('scheduleSubmitButton')));
      await tester.tap(find.byKey(const Key('scheduleSubmitButton')));
      await tester.pumpAndSettle();

      expect(stub.createdPlan?.mode, ScheduleModes.interval);
      expect(stub.createdPlan?.intervalCount, 3);
      expect(stub.createdPlan?.intervalUnit, 'day');
      expect(stub.createdPlan?.weekdays, isNull);
    });

    testWidgets(
        'selected-dates mode requires at least one date and collects '
        'picked dates', (tester) async {
      final stub = _StubScheduleController(initialState: _readyWith(const []));
      await tester.pumpWidget(_buildScreen(stub));
      await tester.pump();

      await _openCreateForm(tester);
      await tester.tap(find.text('Selected dates'));
      await tester.pump();

      await tester.ensureVisible(find.byKey(const Key('scheduleSubmitButton')));
      await tester.tap(find.byKey(const Key('scheduleSubmitButton')));
      await tester.pump();
      expect(find.text('Add at least one date'), findsOneWidget);
      expect(stub.createdPlan, isNull);

      await tester
          .ensureVisible(find.byKey(const Key('scheduleAddDateButton')));
      await tester.tap(find.byKey(const Key('scheduleAddDateButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('scheduleSubmitButton')));
      await tester.tap(find.byKey(const Key('scheduleSubmitButton')));
      await tester.pumpAndSettle();

      final plan = stub.createdPlan;
      expect(plan?.mode, ScheduleModes.selectedDates);
      expect(plan?.selectedDates, hasLength(1));
      expect(plan?.anchorLocalDate, plan?.selectedDates?.single);
    });

    testWidgets('the time zone is chosen by city', (tester) async {
      final stub = _StubScheduleController(initialState: _readyWith(const []));
      await tester.pumpWidget(_buildScreen(stub));
      await tester.pump();

      await _openCreateForm(tester);
      await searchInMenu(tester, 'Time zone', 'makkah', 'Riyadh');
      await _selectAnchorWeekday(tester);
      await tester.ensureVisible(find.byKey(const Key('scheduleSubmitButton')));
      await tester.tap(find.byKey(const Key('scheduleSubmitButton')));
      await tester.pumpAndSettle();

      expect(stub.createdPlan?.timezone, 'Asia/Riyadh');
    });

    testWidgets('the end time is the start plus the chosen duration',
        (tester) async {
      final stub = _StubScheduleController(initialState: _readyWith(const []));
      await tester.pumpWidget(_buildScreen(stub));
      await tester.pump();

      await _openCreateForm(tester);
      await _selectAnchorWeekday(tester);
      await chooseInMenu(tester, 'Duration', '45 minutes');
      await tester.ensureVisible(find.byKey(const Key('scheduleSubmitButton')));
      await tester.tap(find.byKey(const Key('scheduleSubmitButton')));
      await tester.pumpAndSettle();

      expect(stub.createdPlan?.localStartTime, '18:00');
      expect(stub.createdPlan?.localEndTime, '18:45');
      expect(stub.createdPlan?.durationMinutes, 45);
    });

    testWidgets('a typed duration the server refuses is not sent',
        (tester) async {
      final stub = _StubScheduleController(initialState: _readyWith(const []));
      await tester.pumpWidget(_buildScreen(stub));
      await tester.pump();

      await _openCreateForm(tester);
      await _selectAnchorWeekday(tester);
      await chooseInMenu(tester, 'Duration', 'Other');
      final minutes = find.byKey(const Key('durationMinutesField'));
      final submit = find.byKey(const Key('scheduleSubmitButton'));
      const problem =
          'Enter a duration from 1 minute to 31 days (44640 minutes)';
      for (final refused in ['', '0', '44641']) {
        await tester.enterText(minutes, refused);
        await tester.pump();
        expect(find.text(problem), findsNothing);
        // The second try is refused as clearly as the first.
        for (var attempt = 0; attempt < 2; attempt++) {
          if (attempt == 0) FocusManager.instance.primaryFocus?.unfocus();
          await tester.ensureVisible(submit);
          await tester.tap(submit);
          await tester.pumpAndSettle();
          expect(find.text(problem), findsOneWidget);
          expect(tester.widget<TextField>(minutes).focusNode!.hasFocus, isTrue);
        }
      }
      expect(stub.createdPlan, isNull);

      await tester.enterText(minutes, '44640');
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(stub.createdPlan?.durationMinutes, 44640);
      expect(stub.createdPlan?.localEndTime, '18:00');
    });

    testWidgets('a failed save keeps the sheet open with an error copy',
        (tester) async {
      final stub = _StubScheduleController(initialState: _readyWith(const []))
        ..saveSucceeds = false;
      await tester.pumpWidget(_buildScreen(stub));
      await tester.pump();

      await _openCreateForm(tester);
      await _selectAnchorWeekday(tester);
      await tester.ensureVisible(find.byKey(const Key('scheduleSubmitButton')));
      await tester.tap(find.byKey(const Key('scheduleSubmitButton')));
      await tester.pump();

      expect(
        find.text('No connection. Your change was not saved.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('scheduleSubmitButton')), findsOneWidget);
    });
  });

  group('ScheduleEditorScreen edit, stop and occurrence flows', () {
    testWidgets('title edit preserves a past selected-weekday anchor',
        (tester) async {
      final stub = _StubScheduleController(
          initialState: _readyWith([_entry(anchorLocalDate: '2025-10-06')]));
      await tester.pumpWidget(_buildScreen(stub));
      await tester.pump();
      await tester.tap(find.byKey(const Key('scheduleEdit-sched-1')));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const Key('scheduleTitleField')), 'New title');
      await tester.ensureVisible(find.byKey(const Key('scheduleSubmitButton')));
      await tester.tap(find.byKey(const Key('scheduleSubmitButton')));
      await tester.pumpAndSettle();
      expect(stub.changedPlan?.anchorLocalDate, '2025-10-06');
    });

    for (final (start, end, duration) in [
      ('18:00', '19:30', 90),
      ('18:00', '18:50', 50),
      ('23:00', '01:30', 150),
      ('20:00', '20:00', 1440),
      ('20:00', '21:00', 2940),
    ]) {
      testWidgets('a title edit keeps $start for $duration minutes',
          (tester) async {
        tester.view.physicalSize = const Size(800, 1600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final stub = _StubScheduleController(
            initialState: _readyWith([
          _entry(
              anchorLocalDate: '2025-10-06',
              start: start,
              end: end,
              duration: duration)
        ]));
        await tester.pumpWidget(_buildScreen(stub));
        await tester.pump();
        await tester.tap(find.byKey(const Key('scheduleEdit-sched-1')));
        await tester.pumpAndSettle();
        await tester.enterText(
            find.byKey(const Key('scheduleTitleField')), 'New title');
        final submit = find.byKey(const Key('scheduleSubmitButton'));
        await tester.ensureVisible(submit);
        await tester.pumpAndSettle();
        await tester.tap(submit);
        await tester.pumpAndSettle();
        expect(stub.changedPlan?.localStartTime, start);
        expect(stub.changedPlan?.localEndTime, end);
        expect(stub.changedPlan?.durationMinutes, duration);
      });
    }

    testWidgets('date picker allows planning after year 2100', (tester) async {
      final stub = _StubScheduleController(initialState: _readyWith(const []));
      await tester.pumpWidget(_buildScreen(stub));
      await tester.pump();
      await _openCreateForm(tester);
      await tester
          .ensureVisible(find.byKey(const Key('scheduleAnchorDateButton')));
      await tester.tap(find.byKey(const Key('scheduleAnchorDateButton')));
      await tester.pumpAndSettle();
      final picker =
          tester.widget<CalendarDatePicker>(find.byType(CalendarDatePicker));
      expect(picker.lastDate.year, 9999);
    });

    testWidgets('title-only edit preserves an interval anchor', (tester) async {
      final entry = CircleScheduleEntry.fromJson({
        'id': 'sched-1',
        'circle_id': 'circle-1',
        'version': 1,
        'plan': {
          'mode': 'interval',
          'anchor_local_date': '2090-10-06',
          'local_start_time': '18:00',
          'local_end_time': '19:00',
          'duration_minutes': 60,
          'timezone': 'UTC',
          'interval_count': 3,
          'interval_unit': 'week',
        },
      });
      final stub = _StubScheduleController(initialState: _readyWith([entry]));
      await tester.pumpWidget(_buildScreen(stub));
      await tester.pump();
      await tester.tap(find.byKey(const Key('scheduleEdit-sched-1')));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const Key('scheduleTitleField')), 'New title');
      await tester.ensureVisible(find.byKey(const Key('scheduleSubmitButton')));
      await tester.tap(find.byKey(const Key('scheduleSubmitButton')));
      await tester.pumpAndSettle();
      expect(stub.changedPlan?.anchorLocalDate, '2090-10-06');
      expect(stub.changedPlan?.intervalCount, 3);
    });

    testWidgets('failed stop displays a safe error on the list',
        (tester) async {
      final stub = _StubScheduleController(initialState: _readyWith([_entry()]))
        ..saveSucceeds = false;
      await tester.pumpWidget(_buildScreen(stub));
      await tester.pump();
      await tester.tap(find.byKey(const Key('scheduleStop-sched-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('scheduleStopConfirm')));
      await tester.pumpAndSettle();
      expect(find.text('No connection. Your change was not saved.'),
          findsOneWidget);
    });

    testWidgets('edit opens a prefilled form and submits a series change',
        (tester) async {
      final stub = _StubScheduleController(
        initialState: _readyWith([_entry(title: 'Tajweed review')]),
      );
      await tester.pumpWidget(_buildScreen(stub));
      await tester.pump();

      await tester.tap(find.byKey(const Key('scheduleEdit-sched-1')));
      await tester.pumpAndSettle();

      expect(
        _field(tester, const Key('scheduleTitleField')).controller?.text,
        'Tajweed review',
      );
      expect(menuValue(tester, 'Time zone'), startsWith('Cairo · UTC+'));

      await _selectAnchorWeekday(tester);
      await tester.ensureVisible(find.byKey(const Key('scheduleSubmitButton')));
      await tester.tap(find.byKey(const Key('scheduleSubmitButton')));
      await tester.pumpAndSettle();

      expect(stub.changedSchedule?.id, 'sched-1');
      expect(stub.changedPlan?.mode, ScheduleModes.weekdayPattern);
      expect(find.byKey(const Key('scheduleSaveSuccess')), findsOneWidget);
    });

    testWidgets('stop asks for confirmation before stopping the series',
        (tester) async {
      final stub = _StubScheduleController(
        initialState: _readyWith([_entry()]),
      );
      await tester.pumpWidget(_buildScreen(stub));
      await tester.pump();

      await tester.tap(find.byKey(const Key('scheduleStop-sched-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('scheduleStopConfirm')));
      await tester.pumpAndSettle();

      expect(stub.stoppedSchedule?.id, 'sched-1');
    });

    testWidgets('occurrence cancel submits the stable original date',
        (tester) async {
      final stub = _StubScheduleController(
        initialState: _readyWith([_entry()]),
      );
      await tester.pumpWidget(_buildScreen(stub));
      await tester.pump();

      await tester.tap(find.byKey(const Key('scheduleOccurrence-sched-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('occurrenceCancelSwitch')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('occurrenceSubmitButton')));
      await tester.pumpAndSettle();

      expect(stub.occurrenceCancel, isTrue);
      expect(stub.occurrenceDate, isNotNull);
    });

    for (final rtl in [false, true]) {
      testWidgets('one occurrence takes a new start with a duration, rtl: $rtl',
          (tester) async {
        final stub =
            _StubScheduleController(initialState: _readyWith([_entry()]));
        await tester.pumpWidget(_buildScreen(stub, rtl: rtl));
        await tester.pump();
        await tester.tap(find.byKey(const Key('scheduleOccurrence-sched-1')));
        await tester.pumpAndSettle();
        final duration = rtl ? 'مدة جديدة' : 'New duration';
        final unchanged = rtl ? 'بدون تغيير' : 'No change';
        final submit = find.byKey(const Key('occurrenceSubmitButton'));
        final pair = find.text(rtl
            ? 'حدد البداية والمدة معًا'
            : 'Pick both a new start and a new duration');
        expect(menuValue(tester, duration), unchanged);

        // The app does not know this session's own start, so it must ask.
        await chooseInMenu(tester, duration, rtl ? 'ساعة ونصف' : '1.5 hours');
        await tester.ensureVisible(submit);
        await tester.tap(submit);
        await tester.pumpAndSettle();
        expect(pair, findsOneWidget);
        expect(stub.replacement, isNull);

        await tester.tap(find.byKey(const Key('occurrenceKeepTimes')));
        await tester.pumpAndSettle();
        expect(menuValue(tester, duration), unchanged);

        await tester.tap(find.byKey(const Key('startTimeField')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(submit);
        await tester.tap(submit);
        await tester.pumpAndSettle();
        expect(pair, findsOneWidget);

        await chooseInMenu(tester, duration, rtl ? 'ساعتان' : '2 hours');
        await tester.ensureVisible(submit);
        await tester.tap(submit);
        await tester.pumpAndSettle();
        expect(stub.replacement,
            (date: null, start: '18:00', end: '20:00', duration: 120));
      });
    }

    testWidgets('a cancellation leaves out the times chosen before',
        (tester) async {
      final stub =
          _StubScheduleController(initialState: _readyWith([_entry()]));
      await tester.pumpWidget(_buildScreen(stub));
      await tester.pump();
      await tester.tap(find.byKey(const Key('scheduleOccurrence-sched-1')));
      await tester.pumpAndSettle();
      await chooseInMenu(tester, 'New duration', '1.5 hours');
      expect(find.text('Choose'), findsOneWidget);
      await tester.tap(find.byKey(const Key('occurrenceCancelSwitch')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('occurrenceSubmitButton')));
      await tester.pumpAndSettle();
      expect(stub.occurrenceCancel, isTrue);
      expect(stub.replacement,
          (date: null, start: null, end: null, duration: null));
    });

    testWidgets('moving one occurrence to another date leaves its times',
        (tester) async {
      final stub =
          _StubScheduleController(initialState: _readyWith([_entry()]));
      await tester.pumpWidget(_buildScreen(stub));
      await tester.pump();
      await tester.tap(find.byKey(const Key('scheduleOccurrence-sched-1')));
      await tester.pumpAndSettle();
      await tester
          .tap(find.byKey(const Key('occurrenceReplacementDateButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('occurrenceSubmitButton')));
      await tester.pumpAndSettle();
      expect(stub.replacement?.date, isNotNull);
      expect(stub.replacement?.start, isNull);
      expect(stub.replacement?.end, isNull);
      expect(stub.replacement?.duration, isNull);
    });
  });

  group('circle detail entry point', () {
    testWidgets('a teacher opens the schedule manager from circle details',
        (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final stub = _StubScheduleController(
        initialState: _readyWith(const []),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith((_) => StubAuthNotifier()),
            circleDetailProvider('circle-1').overrideWith(
              (_) => Future.value(
                CircleResponse(
                  id: 'circle-1',
                  name: 'Circle',
                  inviteCode: 'HLQ-7X2K',
                  inviteLink: 'https://halaqaty.app/join/HLQ-7X2K',
                  createdAt: DateTime.utc(2026, 8, 1),
                ),
              ),
            ),
            circleMembersProvider('circle-1').overrideWith(
              (_) => Future.value([
                CircleMember(
                  userId: 'teacher-1',
                  displayName: 'Teacher',
                  role: CircleRole.teacher,
                  joinedAt: DateTime.utc(2026, 8, 1),
                ),
              ]),
            ),
            circleSessionsControllerProvider('circle-1')
                .overrideWith((_) => _SpyCircleSessionsController()),
            scheduleControllerProvider(_scope).overrideWith((_) => stub),
          ],
          child: const MaterialApp(
            home: CircleDetailScreen(
              circleId: 'circle-1',
              currentUserId: 'teacher-1',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final scheduleTile = find.byKey(const Key('openCircleSchedule'));
      await tester.ensureVisible(scheduleTile);
      await tester.pumpAndSettle();
      await tester.tap(scheduleTile);
      await tester.pumpAndSettle();

      expect(find.byType(ScheduleEditorScreen), findsOneWidget);
      expect(stub.loadCalls, greaterThanOrEqualTo(1));
    });
  });
}
