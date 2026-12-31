import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/data/queue_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/domain/session_models.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room/room_stage.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room/turn_layout.dart';

import '../../../helpers/small_phone.dart';

const _people = [
  SessionParticipant(
      userId: 'supervisor',
      displayName: 'Khalid',
      role: CircleRole.supervisor,
      isCurrentlyPresent: true),
  SessionParticipant(
      userId: 'teacher',
      displayName: 'Ahmad',
      role: CircleRole.teacher,
      isCurrentlyPresent: true),
  SessionParticipant(
      userId: 'gone',
      displayName: 'Gone',
      role: CircleRole.teacher,
      isCurrentlyPresent: false),
  SessionParticipant(
      userId: 'late',
      displayName: 'Late',
      role: CircleRole.student,
      isCurrentlyPresent: true),
];

void main() {
  for (final scale in [1.0, 1.3, 1.5]) {
    testWidgets('the button beside keeps its word whole at 320dp and ${scale}x',
        (tester) async {
      await useSmallPhone(tester);
      await tester.pumpWidget(MaterialApp(
        theme: halaqatyLightTheme(),
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: Directionality(
                textDirection: TextDirection.rtl, child: child!)),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: DockButtons(
              main: FilledButton(
                  onPressed: () {}, child: const Text('إنهاء التلاوة')),
              beside: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 12)),
                  onPressed: () {},
                  child: const Text('تخطي')),
            ),
          ),
        ),
      ));
      expect(tester.takeException(), isNull);
      final text = tester.renderObject<RenderParagraph>(find.text('تخطي'));
      expect(text.getMaxIntrinsicWidth(double.infinity),
          lessThanOrEqualTo(text.size.width + 0.01));
    });
  }

  group('the seats', () {
    test('are the teachers present, then the round in order', () {
      final seats = roomSeats(
          _queue([
            _entry('Omar', 3, 'waiting'),
            _entry('Sara', 1, 'completed'),
            _entry('Yousef', 2, 'reciting'),
            _entry('Huda', 4, 'skipped'),
          ]),
          _people);
      expect(seats.hidden, 0);
      expect(seats.shown, [
        (name: 'Ahmad', look: SeatLook.plain),
        (name: 'Khalid', look: SeatLook.plain),
        (name: 'Sara', look: SeatLook.done),
        (name: 'Yousef', look: SeatLook.now),
        (name: 'Omar', look: SeatLook.plain),
        (name: 'Huda', look: SeatLook.left),
      ]);
    });

    test('a teacher who recites in the round sits once', () {
      final seats = roomSeats(
          _queue([_entry('Ahmad', 1, 'waiting', id: 'teacher')]), _people);
      expect(seats.shown.where((seat) => seat.name == 'Ahmad'), hasLength(1));
    });

    test('before any round are everyone present', () {
      expect(roomSeats(null, _people).shown.map((seat) => seat.name),
          ['Ahmad', 'Khalid', 'Late']);
    });

    test('of a prepared round follow its order', () {
      final queue = _queue([],
          lifecycle: 'prepared',
          preorder: [
            {'student_id': 'b', 'student_name': 'Sara', 'position': 2},
            {'student_id': 'a', 'student_name': 'Ali', 'position': 1},
          ]);
      expect(roomSeats(queue, const []).shown.map((seat) => seat.name),
          ['Ali', 'Sara']);
    });

    for (final (current, first, last) in [
      (1, 1, 12),
      (20, 14, 25),
      (30, 19, 30),
    ]) {
      test('are 12 around the current one of 30 (at $current)', () {
        final seats = roomSeats(
            _queue([
              for (var i = 1; i <= 30; i++)
                _entry('$i', i, i == current ? 'reciting' : 'waiting'),
            ]),
            const []);
        expect(seats.shown.map((seat) => seat.name),
            [for (var i = first; i <= last; i++) '$i']);
        expect(seats.hidden, 18);
      });
    }
  });

  group('the centre', () {
    for (final (moment, queue, english, arabic) in [
      (
        'no round',
        null,
        ('No round yet', 'Welcome'),
        ('لم تبدأ جولة بعد', 'أهلًا بك')
      ),
      (
        'nobody chosen',
        _queue([_entry('Sara', 1, 'waiting')]),
        ('Next', 'Sara'),
        ('التالي', 'Sara')
      ),
      (
        'chosen',
        _queue([_entry('Sara', 1, 'waiting')], selected: 'Sara'),
        ('Up now', 'Sara'),
        ('جاء الدور', 'Sara')
      ),
      (
        'reciting',
        _queue([_entry('Sara', 1, 'reciting')]),
        ('Reciting now', 'Sara'),
        ('يتلو الآن', 'Sara')
      ),
      (
        'finished',
        _queue([_entry('Sara', 1, 'completed'), _entry('Ali', 2, 'skipped')]),
        ('Round finished', '1 of 2'),
        ('انتهت الجولة', '1 من 2')
      ),
      (
        'a turn of an unknown status',
        _queue([_entry('Sara', 1, 'completed'), _entry('Ali', 2, 'later')]),
        ('Round 1', 'Unknown'),
        ('الجولة 1', 'غير معروف')
      ),
      (
        'an unknown stage',
        _queue([_entry('Sara', 1, 'completed')], lifecycle: 'later'),
        ('Round 1', 'Unknown'),
        ('الجولة 1', 'غير معروف')
      ),
      (
        'prepared',
        _queue([], lifecycle: 'prepared'),
        ('Round 1', 'Ready'),
        ('الجولة 1', 'جاهزة')
      ),
    ]) {
      test(moment, () {
        final en = stageWords(queue, false);
        final ar = stageWords(queue, true);
        expect((en.caption, en.headline), english);
        expect((ar.caption, ar.headline), arabic);
      });
    }
  });

  testWidgets('shows letters, a check on each finished seat, and the round',
      (tester) async {
    await tester.pumpWidget(_stage(RoomStage(
      queue: _queue([
        _entry('Sara', 1, 'completed'),
        _entry('Yousef', 2, 'reciting'),
      ]),
      participants: _people,
    )));
    for (final letter in ['A', 'K', 'S', 'Y']) {
      expect(find.text(letter), findsOneWidget);
    }
    expect(find.byKey(const Key('roomSeatDone')), findsOneWidget);
    expect(find.text('Reciting now'), findsOneWidget);
    expect(find.text('Yousef'), findsOneWidget);
    expect(find.text('Round 1 · Near revision'), findsOneWidget);
  });

  testWidgets('a screen reader hears one sentence, never the drawing',
      (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(_stage(RoomStage(
        queue: _queue([_entry('Sara', 1, 'reciting')]),
        participants: _people)));
    expect(find.bySemanticsLabel('Reciting now: Sara'), findsOneWidget);
    expect(find.bySemanticsLabel('S'), findsNothing);
    expect(find.bySemanticsLabel('A'), findsNothing);
    semantics.dispose();
  });

  testWidgets('large text gives the sentence instead of the drawing',
      (tester) async {
    await useSmallPhone(tester);
    await tester.pumpWidget(_stage(
        RoomStage(
            queue: _queue([_entry('Sara', 1, 'reciting')]),
            participants: _people),
        builder: largeText(TextDirection.ltr)));
    expect(find.byKey(roomCircleKey), findsNothing);
    expect(find.text('Sara'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets("the teacher's circle is the smaller one", (tester) async {
    final queue = _queue([_entry('Sara', 1, 'reciting')]);
    await tester.pumpWidget(_stage(RoomStage(queue: queue)));
    final student = tester.getSize(find.byKey(roomCircleKey));
    await tester.pumpWidget(_stage(RoomStage(queue: queue, small: true)));
    expect(tester.getSize(find.byKey(roomCircleKey)).width,
        lessThan(student.width));
  });

  testWidgets('nothing is said about a round that is still loading',
      (tester) async {
    await tester
        .pumpWidget(_stage(const RoomStage(queue: null, isKnown: false)));
    expect(find.text('No round yet'), findsNothing);
  });

  testWidgets('an erased student has a seat without a letter', (tester) async {
    await tester.pumpWidget(
        _stage(RoomStage(queue: _queue([_entry(null, 1, 'reciting')]))));
    expect(find.byIcon(Icons.person_outline), findsOneWidget);
    expect(find.text('Deleted user'), findsOneWidget);
  });

  for (final (name, theme, stage, now) in [
    (
      'light',
      halaqatyLightTheme(),
      (ColorScheme s) => s.primary,
      (ColorScheme s) => s.secondaryContainer
    ),
    (
      'dark',
      halaqatyDarkTheme(),
      (ColorScheme s) => s.surface,
      (ColorScheme s) => s.primary
    ),
  ]) {
    test('$name colours come from the theme and stay readable', () {
      final scheme = theme.colorScheme;
      expect(scheme.stage, stage(scheme));
      expect(scheme.stageNow, now(scheme));
      for (final (ink, paper) in [
        (scheme.onStage, scheme.stage),
        (scheme.onStageMuted, scheme.stage),
        (scheme.onStage, scheme.stageSeat),
        (scheme.onStageNow, scheme.stageNow),
      ]) {
        expect(_contrast(ink, paper), greaterThanOrEqualTo(4.5));
      }
    });
  }
}

double _contrast(Color a, Color b) {
  final [low, high] = [a.computeLuminance(), b.computeLuminance()]..sort();
  return (high + 0.05) / (low + 0.05);
}

Widget _stage(Widget child, {TransitionBuilder? builder}) => MaterialApp(
      theme: halaqatyLightTheme(),
      builder: builder,
      home: Scaffold(body: ListView(children: [child])),
    );

QueueState _queue(
  List<Map<String, dynamic>> entries, {
  String? selected,
  String lifecycle = 'active',
  List<Map<String, dynamic>> preorder = const [],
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
      'preorder': preorder,
      'entries': entries,
    });

Map<String, dynamic> _entry(String? name, int position, String status,
        {String? id}) =>
    {
      'id': name ?? 'erased',
      'student_id': name == null ? null : id ?? 'student-$name',
      'student_name': name,
      'position': position,
      'status': status,
      'version': 1,
    };
