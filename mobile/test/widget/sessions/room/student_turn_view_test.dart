import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/application/student_turn.dart';
import 'package:halaqaty_mobile/features/sessions/data/queue_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/microphone_control.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/queue/queue_student_panel.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room/room_stage.dart';

import '../../../helpers/small_phone.dart';
import '../../progress/progress_test_app.dart';

const _me = 'student-me';

void main() {
  group('the student reads their turn', () {
    for (final (direction, before, next) in [
      (TextDirection.ltr, '2 students before you', 'You are next'),
      (TextDirection.rtl, 'قبلك طالبان', 'أنت التالي'),
    ]) {
      testWidgets('how many are before them (${direction.name})',
          (tester) async {
        await tester.pumpWidget(_panel(direction, [
          _entry('a', 1, 'reciting'),
          _entry('b', 2, 'waiting'),
          _entry('c', 3, 'waiting'),
          _entry('mine', 4, 'waiting', mine: true),
        ]));
        expect(find.text(before), findsOneWidget);

        await tester.pumpWidget(_panel(direction, [
          _entry('a', 1, 'reciting'),
          _entry('mine', 2, 'waiting', mine: true),
        ]));
        expect(find.text(next), findsOneWidget);
      });
    }

    testWidgets('chosen: it is their turn, and they can still ask to skip',
        (tester) async {
      await tester.pumpWidget(_panel(
          TextDirection.ltr, [_entry('mine', 1, 'waiting', mine: true)],
          selected: 'mine'));
      expect(find.text('Get ready, it is your turn'), findsOneWidget);
      expect(
          find.text('Turn on your microphone at the bottom.'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Skip my turn'), findsOneWidget);
    });

    for (final (direction, words) in [
      (TextDirection.ltr, 'Your assignment: Al-Baqarah 1–3'),
      (TextDirection.rtl, 'واجبك: البقرة 1–3'),
    ]) {
      testWidgets('their own assignment, only on their turn ($direction)',
          (tester) async {
        for (final (status, selected, isShown) in [
          ('waiting', null, false),
          ('waiting', 'mine', true),
          ('reciting', null, true),
          ('completed', null, false),
        ]) {
          await tester.pumpWidget(_panel(
              direction, [_entry('mine', 1, status, mine: true)],
              selected: selected,
              dueRange: (surahId: 2, fromAyah: 1, toSurahId: 2, toAyah: 3)));
          expect(visibleText(words), isShown ? findsOneWidget : findsNothing,
              reason: '$status $selected');
        }
      });
    }

    testWidgets('a new turn is announced once', (tester) async {
      final chosen = [_entry('mine', 1, 'waiting', mine: true)];
      await tester
          .pumpWidget(_panel(TextDirection.ltr, chosen, selected: 'mine'));
      await tester.pump();
      // A later update of the same turn says nothing new.
      await tester.pumpWidget(_panel(
          TextDirection.ltr, [...chosen, _entry('late', 2, 'waiting')],
          selected: 'mine'));
      await tester.pump();
      final announcements = tester.takeAnnouncements();
      expect(announcements.map((a) => a.message), [
        "It's your turn. Open your microphone when you are ready.",
      ]);
    });

    testWidgets('while disconnected nobody is told to speak', (tester) async {
      for (final on in [true, false]) {
        await tester.pumpWidget(_panel(
            TextDirection.ltr, [_entry('mine', 1, 'waiting', mine: true)],
            selected: 'mine',
            isMicrophoneOn: on,
            status: QueueStudentPanelStatus.reconnecting));
        expect(find.text('Get ready, it is your turn'), findsOneWidget);
        expect(find.textContaining('mic'), findsNothing);
      }
    });

    testWidgets('a queue that did not load is not called an empty one',
        (tester) async {
      await tester.pumpWidget(_panel(TextDirection.ltr, null,
          status: QueueStudentPanelStatus.recoverableError));
      expect(find.text('No round yet'), findsNothing);
      await tester.pumpWidget(_panel(TextDirection.ltr, null,
          status: QueueStudentPanelStatus.empty));
      expect(find.text('No round yet'), findsOneWidget);
    });

    testWidgets('an open microphone changes what to do next', (tester) async {
      await tester.pumpWidget(_panel(
          TextDirection.ltr, [_entry('mine', 1, 'waiting', mine: true)],
          selected: 'mine', isMicrophoneOn: true));
      expect(
          find.text('Your microphone is on. You can begin.'), findsOneWidget);
    });

    testWidgets('reciting: the skip action is gone', (tester) async {
      await tester.pumpWidget(_panel(
          TextDirection.ltr, [_entry('mine', 1, 'reciting', mine: true)]));
      expect(find.text('It is your turn now'), findsOneWidget);
      expect(find.byType(TextButton), findsNothing);
    });

    // F-020 contracts/queue-changes.md: a declined student may ask again
    // while waiting.
    for (final (direction, note, action) in [
      (TextDirection.ltr, 'Your turn stays saved for you', 'Skip my turn'),
      (TextDirection.rtl, 'يبقى دورك محفوظًا لك', 'الاعتذار عن الدور'),
    ]) {
      testWidgets('declined while waiting: may ask again (${direction.name})',
          (tester) async {
        await tester.pumpWidget(_panel(
            direction,
            [
              _entry('a', 1, 'reciting'),
              _entry('mine', 2, 'waiting', mine: true),
            ],
            optOut: StudentOptOutStatus.declined));
        expect(find.text(note), findsOneWidget);
        final ask = find.widgetWithText(TextButton, action);
        expect(ask, findsOneWidget);
        expect(tester.widget<TextButton>(ask).onPressed, isNotNull);
        expect(tester.getSize(ask).height, greaterThanOrEqualTo(48));
      });
    }

    testWidgets('a waiting request is closed when the recitation starts',
        (tester) async {
      await tester.pumpWidget(_panel(
          TextDirection.ltr, [_entry('mine', 1, 'reciting', mine: true)],
          optOut: StudentOptOutStatus.declined));
      expect(find.text('Your turn stays saved for you'), findsOneWidget);
      expect(find.byType(TextButton), findsNothing);
    });

    testWidgets('first in a round that has not started is not next yet',
        (tester) async {
      await tester.pumpWidget(_panel(
          TextDirection.ltr, [_entry('mine', 1, 'waiting', mine: true)],
          lifecycle: 'prepared'));
      expect(find.text('You are in the circle'), findsOneWidget);
      expect(find.text('You are next'), findsNothing);
    });

    testWidgets('an early finish is not reported as a skip', (tester) async {
      await tester.pumpWidget(_panel(TextDirection.ltr,
          [_entry('mine', 1, 'skipped', mine: true, byFinish: true)],
          lifecycle: 'finalized'));
      expect(find.text('The teacher finished this round'), findsOneWidget);
      expect(find.text('Your turn was skipped'), findsNothing);
    });

    testWidgets('no round: the turn appears when the teacher prepares one',
        (tester) async {
      await tester.pumpWidget(_panel(TextDirection.ltr, null,
          status: QueueStudentPanelStatus.empty));
      expect(
          find.text(
              'Your turn appears here when the teacher prepares the round.'),
          findsOneWidget);
    });
  });

  group('the circle drawing', () {
    testWidgets('is hidden from the screen reader', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(_panel(TextDirection.ltr, [
        _entry('a', 1, 'reciting'),
        _entry('mine', 2, 'waiting', mine: true),
      ]));
      expect(find.byKey(roomCircleKey), findsOneWidget);
      expect(
          find.descendant(
              of: find.byType(ExcludeSemantics),
              matching: find.byKey(roomCircleKey)),
          findsOneWidget);
      semantics.dispose();
    });

    testWidgets('shows at most 12 seats and a count of the rest',
        (tester) async {
      await tester.pumpWidget(_panel(TextDirection.ltr, [
        for (var i = 1; i <= 30; i++)
          i == 20
              ? _entry('mine', i, 'waiting', mine: true)
              : _entry('s$i', i, 'waiting'),
      ]));
      expect(find.text('+18 more'), findsOneWidget);
    });

    testWidgets('gives way to one sentence at large text', (tester) async {
      await useSmallPhone(tester);
      await tester.pumpWidget(_panel(
          TextDirection.ltr,
          [
            _entry('a', 1, 'reciting'),
            _entry('mine', 2, 'waiting', mine: true),
          ],
          builder: largeText(TextDirection.ltr)));
      expect(find.byKey(roomCircleKey), findsNothing);
      expect(find.text('You are next'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('the microphone when chosen', () {
    testWidgets('is highlighted and never opened for them', (tester) async {
      var opened = 0;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: MicrophoneControl(
            state: const SessionRoomState(
                isAudioLive: true, status: SessionRoomStatus.connected),
            rtl: false,
            maxNoticeHeight: 200,
            highlighted: true,
            onOpen: () => opened++,
            onClose: () {},
            onOpenSettings: () {},
          ),
        ),
      ));
      await tester.pump(const Duration(seconds: 1));
      expect(opened, 0);
      expect(
          find.descendant(
              of: find.byKey(const Key('sessionRoomMicrophone')),
              matching: find.text('Turn on microphone')),
          findsOneWidget);
      final button = tester.widget<ButtonStyleButton>(
          find.byKey(const Key('sessionRoomMicrophone')));
      expect(button, isA<FilledButton>());
      await tester.tap(find.byKey(const Key('sessionRoomMicrophone')));
      expect(opened, 1);
    });

    test('only for a student who is chosen or reciting', () {
      QueueState queue(String status) =>
          _queue([_entry('mine', 1, status, mine: true)],
              selected: status == 'waiting' ? 'mine' : null);
      expect(highlightMicrophone(queue('waiting'), _me, isModerator: false),
          isTrue);
      expect(highlightMicrophone(queue('waiting'), _me, isModerator: true),
          isFalse);
      expect(highlightMicrophone(queue('reciting'), _me, isModerator: false),
          isTrue);
      expect(highlightMicrophone(queue('completed'), _me, isModerator: false),
          isFalse);
    });
  });
}

Widget _panel(
  TextDirection direction,
  List<Map<String, dynamic>>? entries, {
  String? selected,
  String lifecycle = 'active',
  StudentOptOutStatus optOut = StudentOptOutStatus.notRequested,
  QueueStudentPanelStatus status = QueueStudentPanelStatus.ready,
  bool isMicrophoneOn = false,
  RecitationRange? dueRange,
  TransitionBuilder? builder,
}) {
  final theme = builder == null ? null : halaqatyLightTheme();
  final queue = entries == null
      ? null
      : _queue(entries, selected: selected, lifecycle: lifecycle);
  QueueEntry? mine;
  for (final entry in [...?queue?.entries]) {
    if (entry.studentId == _me) mine = entry;
  }
  return MaterialApp(
    theme: theme,
    builder: builder,
    home: Directionality(
      textDirection: direction,
      child: Scaffold(
        body: SizedBox.expand(
          child: QueueStudentPanel(
            queue: queue,
            myEntry: mine,
            status: status,
            optOutStatus: optOut,
            isMicrophoneOn: isMicrophoneOn,
            dueRange: dueRange,
            onRequestOptOut: () {},
          ),
        ),
      ),
    ),
  );
}

QueueState _queue(
  List<Map<String, dynamic>> entries, {
  String? selected,
  String lifecycle = 'active',
}) =>
    QueueState.fromJson({
      'session_id': 'session-1',
      'round_id': 'round-1',
      'round_number': 1,
      'round_type': 'revision',
      'lifecycle': lifecycle,
      'surah_id': 2,
      'from_ayah': 1,
      'to_ayah': 5,
      'grading_required': false,
      'selected_entry_id': selected,
      'version': 1,
      'policy': const {
        'population': 'present_at_activation',
        'unfinished_finalization': 'mark_unfinished_skipped',
        'opt_out': 'approval_required',
        'grade_visibility': 'managers_and_student',
        'grade_correction': 'audited_any_time',
        'version': 1,
      },
      'preorder': const <Object>[],
      'entries': entries,
    });

Map<String, dynamic> _entry(
  String id,
  int position,
  String status, {
  bool mine = false,
  bool byFinish = false,
}) =>
    {
      'id': id,
      'student_id': mine ? _me : 'student-$id',
      'student_name': id,
      'position': position,
      'status': status,
      if (byFinish) 'skipped_by_finish': true,
      'version': 1,
    };
