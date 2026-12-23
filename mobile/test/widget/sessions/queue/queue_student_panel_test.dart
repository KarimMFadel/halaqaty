import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/sessions/data/queue_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/queue/queue_student_panel.dart';

import '../../../helpers/small_phone.dart';
import '../../progress/progress_test_app.dart';

void main() {
  testWidgets('the student sees the assigned range at both ends',
      (tester) async {
    await tester.pumpWidget(_panel(
      direction: TextDirection.rtl,
      queue: QueueState.fromJson({
        ..._queueStateJson(),
        'surah_id': 78,
        'to_surah_id': 114,
        'to_ayah': 6,
      }),
    ));
    expect(visibleText('النبأ 1 – الناس 6'), findsOneWidget);
  });

  for (final direction in TextDirection.values) {
    testWidgets('fits 320dp at 200% text (${direction.name})', (tester) async {
      await useSmallPhone(tester);
      final rtl = direction == TextDirection.rtl;
      final actions = <String>[];
      await tester.pumpWidget(_panel(
        direction: direction,
        theme: halaqatyLightTheme(),
        builder: largeText(direction),
        actions: actions,
        queue: QueueState.fromJson({
          ..._queueStateJson(peerName: 'عبد الرحمن بن محمد الأنصاري'),
          'surah_id': 78,
          'to_surah_id': 114,
          'to_ayah': 6,
        }),
      ));

      await expectReachable(tester,
          visibleText(rtl ? 'النبأ 1 – الناس 6' : 'An-Naba 1 – An-Nas 6'));
      await tapReachable(
          tester, find.text(rtl ? 'الاعتذار عن الدور' : 'Skip my turn'));
      expect(actions, ['opt-out']);
    });
  }

  testWidgets('a screen reader hears the name of the only button in the view',
      (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(_panel(direction: TextDirection.rtl));
    expect(
        tester.getSemantics(find.byType(TextButton)),
        isSemantics(
            label: 'الاعتذار عن الدور', isButton: true, hasTapAction: true));
    semantics.dispose();
  });

  testWidgets('only the current place in the order uses the green accent',
      (tester) async {
    await tester.pumpWidget(
        _panel(direction: TextDirection.ltr, theme: halaqatyDarkTheme()));
    Color? place(String number) => (tester
            .widget<Container>(find
                .ancestor(
                    of: find.text(number), matching: find.byType(Container))
                .first)
            .decoration! as BoxDecoration)
        .color;
    final scheme = halaqatyDarkTheme().colorScheme;
    expect(place('1'), scheme.primary);
    expect(place('2'), scheme.softFill);
  });

  testWidgets(
      'shows the durable student position and hides manager controls (RTL + LTR)',
      (tester) async {
    final semantics = tester.ensureSemantics();
    for (final direction in TextDirection.values) {
      final labels = _StudentPanelLabels(direction == TextDirection.rtl);
      await tester.pumpWidget(_panel(direction: direction));

      expect(find.bySemanticsLabel(labels.yourPosition(2)), findsOneWidget);
      expect(find.bySemanticsLabel(labels.position(1)), findsOneWidget);
      expect(find.bySemanticsLabel(labels.reciting), findsOneWidget);
      for (final control in labels.managerControls) {
        expect(find.bySemanticsLabel(control), findsNothing);
      }
    }
    semantics.dispose();
  });

  testWidgets('renders every humane opt-out request state (RTL + LTR)',
      (tester) async {
    final semantics = tester.ensureSemantics();
    for (final direction in TextDirection.values) {
      final labels = _StudentPanelLabels(direction == TextDirection.rtl);
      final actions = <String>[];

      // Not requested: the student can ask to opt out.
      await tester.pumpWidget(_panel(
        direction: direction,
        actions: actions,
        optOutStatus: StudentOptOutStatus.notRequested,
      ));
      expect(find.bySemanticsLabel(labels.optOutAction), findsOneWidget);
      await tester.tap(find.bySemanticsLabel(labels.optOutAction));
      expect(actions, ['opt-out']);
      actions.clear();

      // Requesting: in flight, no second command.
      await tester.pumpWidget(_panel(
        direction: direction,
        actions: actions,
        optOutStatus: StudentOptOutStatus.requesting,
      ));
      expect(find.bySemanticsLabel(labels.optOutRequesting), findsOneWidget);
      await tester.tap(
        find.bySemanticsLabel(labels.optOutRequesting),
        warnIfMissed: false,
      );
      expect(actions, isEmpty);

      // Pending: awaiting the manager decision, no repeat request.
      await tester.pumpWidget(_panel(
        direction: direction,
        optOutStatus: StudentOptOutStatus.pending,
      ));
      expect(find.bySemanticsLabel(labels.optOutPending), findsOneWidget);
      expect(find.bySemanticsLabel(labels.optOutAction), findsNothing);

      // Declined: humane feedback and the entry remains waiting.
      await tester.pumpWidget(_panel(
        direction: direction,
        optOutStatus: StudentOptOutStatus.declined,
      ));
      expect(find.bySemanticsLabel(labels.optOutDeclined), findsOneWidget);
      expect(find.bySemanticsLabel(labels.yourPosition(2)), findsOneWidget);
      expect(find.bySemanticsLabel(labels.optOutAction), findsOneWidget);

      // Approved / auto-approved: opted out, no turn expectations left.
      for (final (status, message) in [
        (StudentOptOutStatus.approved, labels.optOutApproved),
        (StudentOptOutStatus.autoApproved, labels.optOutAutoApproved),
      ]) {
        await tester.pumpWidget(_panel(
          direction: direction,
          optOutStatus: status,
          queue: _queueState(myStatus: 'opted_out'),
          myEntry: _myEntry(status: 'opted_out'),
        ));
        expect(find.bySemanticsLabel(message), findsOneWidget);
        expect(find.bySemanticsLabel(labels.optedOut), findsOneWidget);
        expect(find.bySemanticsLabel(labels.waiting), findsNothing);
      }
    }
    semantics.dispose();
  });

  for (final direction in TextDirection.values) {
    for (final (status, english, arabic) in [
      ('completed', 'Completed', 'تمت التلاوة'),
      ('skipped', 'Skipped', 'تم التخطي'),
    ]) {
      testWidgets('a $status turn has nothing left to ask (${direction.name})',
          (tester) async {
        for (final optOut in [
          StudentOptOutStatus.notRequested,
          StudentOptOutStatus.pending,
        ]) {
          await tester.pumpWidget(_panel(
            direction: direction,
            optOutStatus: optOut,
            queue: _queueState(myStatus: status),
            myEntry: _myEntry(status: status),
          ));

          expect(find.text(direction == TextDirection.rtl ? arabic : english),
              findsOneWidget);
          expect(find.byType(TextButton), findsNothing);
          expect(
              find.text(_StudentPanelLabels(direction == TextDirection.rtl)
                  .optOutPending),
              findsNothing);
        }
      });
    }
  }

  testWidgets('a student who opted out before cannot ask again',
      (tester) async {
    await tester.pumpWidget(_panel(
      direction: TextDirection.rtl,
      queue: _queueState(myStatus: 'opted_out'),
      myEntry: _myEntry(status: 'opted_out'),
    ));
    expect(find.byType(TextButton), findsNothing);
  });

  testWidgets('keeps the opt-out action disabled while the queue is not ready',
      (tester) async {
    final semantics = tester.ensureSemantics();
    for (final status in [
      QueueStudentPanelStatus.loading,
      QueueStudentPanelStatus.reconnecting,
      QueueStudentPanelStatus.recoverableError,
    ]) {
      final actions = <String>[];
      await tester.pumpWidget(_panel(
        direction: TextDirection.ltr,
        actions: actions,
        status: status,
      ));

      final button = tester
          .widget<TextButton>(find.widgetWithText(TextButton, 'Skip my turn'));
      expect(button.onPressed, isNull, reason: '$status must stay read-only');
      await tester.tap(
        find.bySemanticsLabel('Skip my turn'),
        warnIfMissed: false,
      );
      expect(actions, isEmpty);
    }
    semantics.dispose();
  });

  testWidgets('renders entries in position order with an own-row badge',
      (tester) async {
    for (final direction in TextDirection.values) {
      await tester.pumpWidget(_panel(direction: direction));

      expect(find.text(direction == TextDirection.rtl ? 'أنت' : 'You'),
          findsOneWidget);
      // Position order: the peer at position 1 renders above my position 2.
      final peer = tester.getTopLeft(find.text('مريم').last);
      final mine = tester.getTopLeft(find.text('خالد'));
      expect(peer.dy, lessThan(mine.dy));
    }
  });

  testWidgets(
      'keeps the last order while reconnecting, then the authoritative one (RTL + LTR)',
      (tester) async {
    final semantics = tester.ensureSemantics();
    for (final direction in TextDirection.values) {
      final labels = _StudentPanelLabels(direction == TextDirection.rtl);

      await tester.pumpWidget(_panel(
        direction: direction,
        status: QueueStudentPanelStatus.reconnecting,
      ));
      expect(find.bySemanticsLabel(labels.yourPosition(2)), findsOneWidget);

      // Connectivity restored: the authoritative snapshot replaces the state.
      await tester.pumpWidget(_panel(
        direction: direction,
        queue: _queueState(myPosition: 3),
        myEntry: _myEntry(position: 3),
      ));
      expect(find.bySemanticsLabel(labels.yourPosition(3)), findsOneWidget);
      expect(find.bySemanticsLabel(labels.yourPosition(2)), findsNothing);
    }
    semantics.dispose();
  });

  testWidgets(
      'shows Arabic empty-state guidance with no opt-out action (RTL + LTR)',
      (tester) async {
    final semantics = tester.ensureSemantics();
    for (final direction in TextDirection.values) {
      final labels = _StudentPanelLabels(direction == TextDirection.rtl);
      await tester.pumpWidget(_panel(
        direction: direction,
        queue: null,
        myEntry: null,
        status: QueueStudentPanelStatus.empty,
      ));

      expect(find.text(labels.emptyGuidance), findsOneWidget);
      expect(find.bySemanticsLabel(labels.optOutAction), findsNothing);
    }
    semantics.dispose();
  });

  testWidgets(
      'meets accessibility: 48dp targets and live-region feedback (RTL + LTR)',
      (tester) async {
    final semantics = tester.ensureSemantics();
    for (final direction in TextDirection.values) {
      final labels = _StudentPanelLabels(direction == TextDirection.rtl);

      await tester.pumpWidget(_panel(direction: direction));
      final target = tester.getSize(find.bySemanticsLabel(labels.optOutAction));
      expect(target.width, greaterThanOrEqualTo(48));
      expect(target.height, greaterThanOrEqualTo(48));

      await tester.pumpWidget(_panel(
        direction: direction,
        optOutStatus: StudentOptOutStatus.pending,
      ));
      final announcement =
          tester.getSemantics(find.bySemanticsLabel(labels.optOutPending));
      expect(announcement.flagsCollection.isLiveRegion, isTrue);
    }
    semantics.dispose();
  });

  testWidgets(
      'announces the student position and turn state in a live region (RTL + LTR)',
      (tester) async {
    final semantics = tester.ensureSemantics();
    for (final direction in TextDirection.values) {
      final labels = _StudentPanelLabels(direction == TextDirection.rtl);
      // While a request waits, the row says the state instead of the action.
      await tester.pumpWidget(_panel(
          direction: direction, optOutStatus: StudentOptOutStatus.pending));

      final position =
          tester.getSemantics(find.bySemanticsLabel(labels.yourPosition(2)));
      expect(position.flagsCollection.isLiveRegion, isTrue);
      final turnState =
          tester.getSemantics(find.bySemanticsLabel(labels.waiting));
      expect(turnState.flagsCollection.isLiveRegion, isTrue);
    }
    semantics.dispose();
  });
}

Widget _panel({
  required TextDirection direction,
  ThemeData? theme,
  TransitionBuilder? builder,
  List<String> actions = const [],
  QueueState? queue,
  QueueEntry? myEntry,
  QueueStudentPanelStatus status = QueueStudentPanelStatus.ready,
  StudentOptOutStatus optOutStatus = StudentOptOutStatus.notRequested,
}) {
  queue ??= _queueState();
  myEntry ??= _myEntry();
  return MaterialApp(
    theme: theme,
    builder: builder,
    home: Directionality(
      textDirection: direction,
      child: Scaffold(
        body: SizedBox.expand(
          child: QueueStudentPanel(
            queue: queue,
            myEntry: myEntry,
            status: status,
            optOutStatus: optOutStatus,
            onRequestOptOut: () => actions.add('opt-out'),
          ),
        ),
      ),
    ),
  );
}

QueueState _queueState({String myStatus = 'waiting', int myPosition = 2}) =>
    QueueState.fromJson(
        _queueStateJson(myStatus: myStatus, myPosition: myPosition));

Map<String, dynamic> _queueStateJson(
        {String myStatus = 'waiting',
        int myPosition = 2,
        String peerName = 'مريم'}) =>
    {
      'session_id': 'session-1',
      'round_id': 'round-1',
      'round_number': 1,
      'round_type': 'revision',
      'lifecycle': 'active',
      'surah_id': 2,
      'from_ayah': 1,
      'to_ayah': 5,
      'grading_required': false,
      'selected_entry_id': 'entry-1',
      'version': 1,
      'policy': {
        'population': 'present_at_activation',
        'unfinished_finalization': 'mark_unfinished_skipped',
        'opt_out': 'approval_required',
        'grade_visibility': 'managers_and_student',
        'grade_correction': 'audited_any_time',
        'version': 1,
      },
      'preorder': const [],
      'entries': [
        _entryJson(
          'entry-1',
          studentId: 'student-1',
          name: peerName,
          position: 1,
          status: 'reciting',
        ),
        _entryJson(
          'entry-2',
          studentId: 'student-me',
          name: 'خالد',
          position: myPosition,
          status: myStatus,
        ),
      ],
    };

QueueEntry _myEntry({String status = 'waiting', int position = 2}) =>
    QueueEntry.fromJson(_entryJson(
      'entry-2',
      studentId: 'student-me',
      name: 'خالد',
      position: position,
      status: status,
    ));

Map<String, dynamic> _entryJson(
  String id, {
  required String studentId,
  required String name,
  required int position,
  required String status,
}) =>
    {
      'id': id,
      'student_id': studentId,
      'student_name': name,
      'position': position,
      'status': status,
      'version': 1,
    };

/// Arabic-first labels pinned for the T047 student panel; the LTR column
/// mirrors the bilingual pattern of `queue_manager_panel.dart`.
class _StudentPanelLabels {
  const _StudentPanelLabels(this.rtl);

  final bool rtl;

  String get optOutAction => rtl ? 'الاعتذار عن الدور' : 'Skip my turn';
  String get optOutRequesting =>
      rtl ? 'جارٍ إرسال الاعتذار...' : 'Sending your request...';
  String get optOutPending => rtl
      ? 'اعتذارك بانتظار موافقة المعلم'
      : 'Waiting for the teacher to answer your request';
  String get optOutDeclined =>
      rtl ? 'يبقى دورك محفوظًا لك' : 'Your turn stays saved for you';
  String get optOutApproved =>
      rtl ? 'قُبل اعتذارك عن الدور' : 'Your skip request was accepted';
  String get optOutAutoApproved =>
      rtl ? 'تم اعتماد الاعتذار تلقائيًا' : 'Accepted automatically';
  String get waiting => rtl ? 'بانتظار الدور' : 'Waiting';
  String get reciting => rtl ? 'يتلو الآن' : 'Reciting';
  String get optedOut => rtl ? 'معتذر' : 'Opted out';
  String get emptyGuidance => rtl
      ? 'سيظهر دورك هنا عندما يجهّز المعلم الجولة.'
      : 'Your turn appears here when the teacher prepares the round.';

  String yourPosition(int position) =>
      rtl ? 'موضعك: $position' : 'Your position: $position';
  String position(int position) =>
      rtl ? 'الموضع $position' : 'Position $position';

  List<String> get managerControls => rtl
      ? const [
          'إعداد الجولة',
          'إعادة ترتيب الدور',
          'نقل الطالب',
          'اختيار التالي',
          'بدء التلاوة',
          'تخطي الدور',
          'إعادة تعيين الجولة',
          'إعدادات الدور',
        ]
      : const [
          'Prepare round',
          'Reorder queue',
          'Move student',
          'Select next',
          'Start recitation',
          'Skip turn',
          'Reset round',
          'Queue settings',
        ];
}
