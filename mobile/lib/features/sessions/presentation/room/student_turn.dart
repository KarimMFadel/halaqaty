import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:halaqaty_mobile/core/deleted_user.dart';
import 'package:halaqaty_mobile/features/sessions/data/queue_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

/// Where the student stands in the current round.
enum StudentTurnKind {
  noRound,
  notInRound,
  waiting,
  chosen,
  reciting,
  finished,
  skipped,
  finishedByTeacher,
  optedOut,
}

/// The student's own turn, read from the queue (F-020 story 2).
class StudentTurn {
  const StudentTurn({
    required this.kind,
    this.entryId,
    this.before = 0,
    this.canAskToSkip = false,
    this.current,
  });

  final StudentTurnKind kind;

  /// The student's own entry, when they are in the round.
  final String? entryId;

  /// Waiting turns placed before the student's own.
  final int before;

  /// Only while waiting or chosen in an active round; the server checks again.
  final bool canAskToSkip;

  /// Another student reciting now, or chosen and not yet started. A null
  /// name is an erased student.
  final ({bool reciting, String? name})? current;
}

/// Gives the student's state, how many are before them, and whether they may
/// ask to skip. It holds every rule so the view only draws it.
StudentTurn studentTurn(QueueState? queue, String? currentUserId) {
  if (queue == null) return const StudentTurn(kind: StudentTurnKind.noRound);
  QueueEntry? mine;
  QueueEntry? reciting;
  QueueEntry? chosen;
  for (final entry in queue.entries) {
    if (currentUserId != null && entry.studentId == currentUserId) {
      mine = entry;
    }
    if (entry.status == 'reciting') reciting = entry;
    if (entry.id == queue.selectedEntryId && entry.status == 'waiting') {
      chosen = entry;
    }
  }
  final other = reciting ?? chosen;
  final current = other == null || other.id == mine?.id
      ? null
      : (reciting: other.status == 'reciting', name: other.studentName);
  StudentTurn turn(StudentTurnKind kind,
          {int before = 0, bool canAskToSkip = false}) =>
      StudentTurn(
        kind: kind,
        entryId: mine?.id,
        before: before,
        canAskToSkip: canAskToSkip,
        current: current,
      );

  if (mine == null) return turn(StudentTurnKind.notInRound);
  final finalized = queue.lifecycle == 'finalized';
  if (finalized && (mine.skippedByFinish || _unfinished(mine.status))) {
    // Under preserve_last_state an unfinished turn keeps its status; either
    // way the teacher ended the round, not this student's turn.
    return turn(StudentTurnKind.finishedByTeacher);
  }
  final active = queue.lifecycle == 'active';
  final waitingBefore = queue.entries
      .where((e) => e.status == 'waiting' && e.position < mine!.position)
      .length;
  return switch (mine.status) {
    'waiting' when mine.id == queue.selectedEntryId =>
      turn(StudentTurnKind.chosen, canAskToSkip: active),
    'waiting' => turn(StudentTurnKind.waiting,
        before: waitingBefore, canAskToSkip: active),
    'reciting' => turn(StudentTurnKind.reciting),
    'completed' => turn(StudentTurnKind.finished),
    'skipped' => turn(StudentTurnKind.skipped),
    'opted_out' => turn(StudentTurnKind.optedOut),
    _ => turn(StudentTurnKind.notInRound),
  };
}

bool _unfinished(String status) => status == 'waiting' || status == 'reciting';

/// Highlights a student's own microphone while their chosen turn waits for
/// it. The room never opens it for them (FR-018).
bool highlightMicrophone(QueueState? queue, String? currentUserId,
        {required bool isModerator}) =>
    !isModerator &&
    studentTurn(queue, currentUserId).kind == StudentTurnKind.chosen;

/// The seats a circle drawing shows: all of them up to 12, otherwise the 12
/// nearest the student's own, and how many are left out.
({List<int> shown, int hidden}) studentCircleSeats(
    List<int> positions, int? mine) {
  const most = 12;
  if (positions.length <= most) return (shown: positions, hidden: 0);
  final index = mine == null ? -1 : positions.indexOf(mine);
  final start = index < 0
      ? 0
      : (index - most ~/ 2).clamp(0, positions.length - most).toInt();
  return (
    shown: positions.sublist(start, start + most),
    hidden: positions.length - most,
  );
}

const studentCircleKey = Key('studentTurnCircle');

/// The student's turn in words, with a small circle drawing of the round.
/// The drawing is hidden from the screen reader, which hears the same facts
/// as text; at large text it gives way to the sentence alone.
class StudentTurnView extends StatefulWidget {
  const StudentTurnView({super.key, required this.queue, required this.me});

  final QueueState queue;
  final String? me;

  @override
  State<StudentTurnView> createState() => _StudentTurnViewState();
}

class _StudentTurnViewState extends State<StudentTurnView> {
  String? _announcedEntry;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _announce());
  }

  @override
  void didUpdateWidget(StudentTurnView oldWidget) {
    super.didUpdateWidget(oldWidget);
    _announce();
  }

  /// A new turn is announced once (FR-022): the same chosen entry is never
  /// announced again on a later update.
  void _announce() {
    if (!mounted) return;
    final turn = studentTurn(widget.queue, widget.me);
    if (turn.kind != StudentTurnKind.chosen) return;
    final key = '${widget.queue.roundId}/${turn.entryId}';
    if (_announcedEntry == key) return;
    _announcedEntry = key;
    final direction = Directionality.of(context);
    unawaited(SemanticsService.sendAnnouncement(
      View.of(context),
      SessionUiLabels.yourTurnNow(direction == TextDirection.rtl),
      direction,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final turn = studentTurn(widget.queue, widget.me);
    final theme = Theme.of(context);
    final line = _line(turn, rtl);
    final current = switch (turn.current) {
      null => null,
      (reciting: true, :final name) =>
        SessionUiLabels.recitingNow(nameOrDeletedUser(name, rtl: rtl), rtl),
      (reciting: false, :final name) =>
        SessionUiLabels.upNow(nameOrDeletedUser(name, rtl: rtl), rtl),
    };
    final largeText = MediaQuery.textScalerOf(context).scale(10) > 15;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!largeText && turn.kind != StudentTurnKind.notInRound)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: ExcludeSemantics(
                child: _Circle(queue: widget.queue, me: turn.entryId)),
          ),
        if (line != null)
          Semantics(
            container: true,
            liveRegion: true,
            child: Text(
              line,
              style: theme.textTheme.titleMedium?.copyWith(
                  color: turn.kind == StudentTurnKind.chosen
                      ? theme.colorScheme.primary
                      : null),
            ),
          ),
        if (current != null) Text(current, style: theme.textTheme.bodyMedium),
      ],
    );
  }

  String? _line(StudentTurn turn, bool rtl) => switch (turn.kind) {
        StudentTurnKind.noRound => null,
        StudentTurnKind.notInRound => SessionUiLabels.notInRound(rtl),
        StudentTurnKind.waiting =>
          SessionUiLabels.studentsBefore(turn.before, rtl),
        StudentTurnKind.chosen => SessionUiLabels.yourTurnNow(rtl),
        StudentTurnKind.reciting => SessionUiLabels.youAreReciting(rtl),
        StudentTurnKind.finished => SessionUiLabels.yourTurnDone(rtl),
        StudentTurnKind.skipped => SessionUiLabels.yourTurnSkipped(rtl),
        StudentTurnKind.finishedByTeacher =>
          SessionUiLabels.teacherFinishedRound(rtl),
        StudentTurnKind.optedOut => SessionUiLabels.youOptedOut(rtl),
      };
}

class _Circle extends StatelessWidget {
  const _Circle({required this.queue, required this.me});

  final QueueState queue;
  final String? me;

  @override
  Widget build(BuildContext context) {
    final entries = [...queue.entries]
      ..sort((a, b) => a.position.compareTo(b.position));
    final mine = entries.where((e) => e.id == me).firstOrNull;
    final seats = studentCircleSeats(
        [for (final e in entries) e.position], mine?.position);
    final byPosition = {for (final e in entries) e.position: e};
    final scheme = Theme.of(context).colorScheme;
    Color colorOf(QueueEntry entry) {
      if (entry.id == me) return scheme.primary;
      if (entry.status == 'reciting' || entry.id == queue.selectedEntryId) {
        return scheme.tertiary;
      }
      if (entry.status == 'waiting') return scheme.outline;
      return scheme.outlineVariant;
    }

    return Row(
      key: studentCircleKey,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        SizedBox.square(
          dimension: 120,
          child: CustomPaint(
            painter: _SeatsPainter([
              for (final position in seats.shown)
                (
                  color: colorOf(byPosition[position]!),
                  filled: byPosition[position]!.id == me ||
                      byPosition[position]!.status == 'reciting',
                ),
            ]),
          ),
        ),
        if (seats.hidden > 0) ...[
          const SizedBox(width: 8),
          Text('+${seats.hidden}',
              style: Theme.of(context).textTheme.bodyMedium),
        ],
      ],
    );
  }
}

class _SeatsPainter extends CustomPainter {
  _SeatsPainter(this.seats);

  final List<({Color color, bool filled})> seats;

  @override
  void paint(Canvas canvas, Size size) {
    if (seats.isEmpty) return;
    final center = size.center(Offset.zero);
    const seatRadius = 8.0;
    final ring = size.shortestSide / 2 - seatRadius - 2;
    for (var i = 0; i < seats.length; i++) {
      final angle = -math.pi / 2 + 2 * math.pi * i / seats.length;
      final offset = center + Offset(math.cos(angle), math.sin(angle)) * ring;
      final paint = Paint()
        ..color = seats[i].color
        ..style = seats[i].filled ? PaintingStyle.fill : PaintingStyle.stroke
        ..strokeWidth = 2;
      canvas.drawCircle(offset, seatRadius, paint);
    }
  }

  @override
  bool shouldRepaint(_SeatsPainter oldDelegate) =>
      oldDelegate.seats.length != seats.length ||
      [for (var i = 0; i < seats.length; i++) oldDelegate.seats[i] != seats[i]]
          .any((changed) => changed);
}
