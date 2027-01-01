import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/core/deleted_user.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/core/server_value.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/data/queue_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/domain/session_models.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

/// Whether text is so large that the circle gives way to one sentence and
/// things side by side stack.
bool roomUsesLargeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(10) > 15;

/// The turn that is reciting, or chosen and not yet started.
QueueEntry? currentTurn(QueueState? queue) {
  if (queue == null || queue.lifecycle != 'active') return null;
  for (final entry in queue.entries) {
    if (entry.status == 'reciting') return entry;
  }
  for (final entry in queue.entries) {
    if (entry.id == queue.selectedEntryId && entry.status == 'waiting') {
      return entry;
    }
  }
  return null;
}

/// How a seat is drawn.
enum SeatLook { plain, done, now, left }

/// One person in the circle. A null name is an erased student.
typedef RoomSeat = ({String? name, SeatLook look});

/// The seats to draw: the teachers present, then the round's students in
/// order. Without a round, everyone present. Beyond [most], the current
/// person and those nearest in order, and how many are left out (research
/// section 10).
({List<RoomSeat> shown, int hidden}) roomSeats(
    QueueState? queue, List<SessionParticipant> participants) {
  const most = 12;
  final entries = [...?queue?.entries]
    ..sort((a, b) => a.position.compareTo(b.position));
  final preorder = [
    if (queue?.lifecycle == 'prepared') ...queue!.preorder,
  ]..sort((a, b) => a.position.compareTo(b.position));
  final inRound = {
    for (final entry in entries) entry.studentId,
    for (final student in preorder) student.studentId,
  };
  final present = participants.where((p) =>
      p.isCurrentlyPresent &&
      p.displayName != null &&
      !inRound.contains(p.userId));
  RoomSeat person(SessionParticipant p) =>
      (name: p.displayName, look: SeatLook.plain);
  final current = currentTurn(queue);
  final seats = <RoomSeat>[
    for (final role in [CircleRole.teacher, CircleRole.supervisor])
      ...present.where((p) => p.role == role).map(person),
  ];
  // Who the drawing is about: the current turn, or the next one.
  var focus = 0;
  if (queue == null) {
    seats.addAll(present.where((p) => !p.role.isStaff).map(person));
  } else if (preorder.isNotEmpty) {
    seats.addAll(
        preorder.map((s) => (name: s.studentName, look: SeatLook.plain)));
  } else {
    final about = current ??
        entries.where((entry) => entry.status == 'waiting').firstOrNull;
    for (final entry in entries) {
      if (entry.id == about?.id) focus = seats.length;
      seats.add((
        name: entry.studentName,
        look: entry.id == current?.id
            ? SeatLook.now
            : switch (entry.status) {
                'completed' => SeatLook.done,
                'skipped' || 'opted_out' => SeatLook.left,
                _ => SeatLook.plain,
              },
      ));
    }
  }
  if (seats.length <= most) return (shown: seats, hidden: 0);
  final start = (focus - most ~/ 2).clamp(0, seats.length - most);
  return (
    shown: seats.sublist(start, start + most),
    hidden: seats.length - most,
  );
}

/// What the circle says in its centre: a caption and the name or fact under it.
({String caption, String headline}) stageWords(QueueState? queue, bool rtl) {
  if (queue == null) {
    return (
      caption: SessionUiLabels.noRoundYet(rtl),
      headline: SessionUiLabels.welcome(rtl)
    );
  }
  if (queue.lifecycle == 'prepared') {
    return (
      caption: SessionUiLabels.roundNumber(queue.roundNumber, rtl),
      headline: SessionUiLabels.ready(rtl)
    );
  }
  String nameOf(QueueEntry entry) =>
      nameOrDeletedUser(entry.studentName, rtl: rtl);
  if (currentTurn(queue) case final current?) {
    return (
      caption: current.status == 'reciting'
          ? (rtl ? SessionUiLabels.reciting : 'Reciting now')
          : SessionUiLabels.entryStatus('selected', rtl),
      headline: nameOf(current)
    );
  }
  final entries = [...queue.entries]
    ..sort((a, b) => a.position.compareTo(b.position));
  if (queue.lifecycle == 'active') {
    if (entries.isEmpty) {
      return (
        caption: SessionUiLabels.roundNumber(queue.roundNumber, rtl),
        headline: SessionUiLabels.waitingForStudents(rtl)
      );
    }
    for (final entry in entries) {
      if (entry.status == 'waiting') {
        return (caption: SessionUiLabels.next(rtl), headline: nameOf(entry));
      }
    }
  }
  if (!queue.isKnownStage ||
      (queue.lifecycle == 'active' && queue.hasUnknownTurn)) {
    return (
      caption: SessionUiLabels.roundNumber(queue.roundNumber, rtl),
      headline: unknownValueLabel(rtl)
    );
  }
  return (
    caption: SessionUiLabels.roundFinished(rtl),
    headline: SessionUiLabels.countOf(
        entries.where((entry) => entry.status == 'completed').length,
        entries.length,
        rtl)
  );
}

const roomCircleKey = Key('roomCircle');

/// The area under the header: the circle, whose turn it is, and the round.
///
/// The drawing is hidden from the screen reader, which hears the same facts
/// as text. At large text, or [asLine], it gives way to that sentence.
class RoomStage extends StatelessWidget {
  const RoomStage({
    super.key,
    required this.queue,
    this.participants = const [],
    this.isKnown = true,
    this.small = false,
    this.asLine = false,
  });

  final QueueState? queue;
  final List<SessionParticipant> participants;

  /// False while loading, or after a failure, with no round to show: nothing
  /// is said about one.
  final bool isKnown;

  /// The teacher works more than watches, so their circle is smaller.
  final bool small;

  /// Only the words, to leave the room to grading.
  final bool asLine;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final queue = this.queue;
    final words = isKnown ? stageWords(queue, rtl) : null;
    final seats = roomSeats(queue, participants);
    final muted =
        theme.textTheme.bodyMedium?.copyWith(color: scheme.onStageMuted);
    final centre = words == null
        ? null
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(words.caption,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: scheme.onStageMuted)),
              Text(words.headline,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium?.copyWith(
                      fontSize: small && !asLine ? 18 : 20,
                      height: 1.35,
                      color: scheme.onStage)),
            ],
          );
    final line = asLine || roomUsesLargeText(context);
    return DecoratedBox(
      key: const Key('roomStage'),
      decoration: BoxDecoration(
        color: scheme.stage,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(28)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              container: true,
              // A student's own card announces their turn; the teacher
              // follows everyone's.
              liveRegion: small,
              label:
                  words == null ? null : '${words.caption}: ${words.headline}',
              child: ExcludeSemantics(
                child: line
                    ? centre ?? const SizedBox.shrink()
                    : Center(
                        child: _Circle(
                          key: roomCircleKey,
                          seats: seats.shown,
                          diameter: small ? 172 : 216,
                          seat: small ? 38 : 44,
                          centre: centre,
                        ),
                      ),
              ),
            ),
            if (!line && seats.hidden > 0)
              ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(SessionUiLabels.moreSeats(seats.hidden, rtl),
                      textAlign: TextAlign.center, style: muted),
                ),
              ),
            if (queue != null) ...[
              const SizedBox(height: 8),
              Text(
                '${SessionUiLabels.roundNumber(queue.roundNumber, rtl)} · '
                '${SessionUiLabels.roundTypeLabel(queue.roundType, rtl)}',
                textAlign: TextAlign.center,
                style: muted,
              ),
              Text(
                queue.range.text(rtl: rtl),
                textAlign: TextAlign.center,
                style:
                    theme.textTheme.bodyMedium?.copyWith(color: scheme.onStage),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Circle extends StatelessWidget {
  const _Circle({
    super.key,
    required this.seats,
    required this.diameter,
    required this.seat,
    required this.centre,
  });

  final List<RoomSeat> seats;
  final double diameter;

  /// The widest a seat may be; many seats shrink to stay apart.
  final double seat;
  final Widget? centre;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Reading order around the ring: clockwise in English, the other way in
    // Arabic, starting at the top.
    final way = Directionality.of(context) == TextDirection.rtl ? -1 : 1;
    final ring = (diameter - seat) / 2;
    final size = seats.length < 3
        ? seat
        : math.min(seat, 2 * ring * math.sin(math.pi / seats.length) - 6);
    final inside = 2 * ring - seat - 12;
    // The halo and the check mark reach a little past the seat.
    const reach = 6.0;
    return SizedBox.square(
      dimension: diameter,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: Padding(
              padding: EdgeInsets.all(seat / 2),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: scheme.stageRing, width: 2),
                ),
              ),
            ),
          ),
          for (final (index, person) in seats.indexed)
            Positioned(
              left: diameter / 2 +
                  ring * math.cos(_angle(index, way)) -
                  size / 2 -
                  reach,
              top: diameter / 2 +
                  ring * math.sin(_angle(index, way)) -
                  size / 2 -
                  reach,
              width: size + 2 * reach,
              height: size + 2 * reach,
              child: _Seat(person: person, size: size, reach: reach),
            ),
          if (centre case final centre?)
            Center(
              child: SizedBox.square(
                dimension: inside,
                // A long name wraps, then shrinks, and never meets a seat.
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: inside),
                    child: centre,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  double _angle(int index, int way) =>
      -math.pi / 2 + way * 2 * math.pi * index / seats.length;
}

class _Seat extends StatelessWidget {
  const _Seat({required this.person, required this.size, required this.reach});

  final RoomSeat person;
  final double size;
  final double reach;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final isNow = person.look == SeatLook.now;
    final isDone = person.look == SeatLook.done;
    final ink = isNow ? scheme.onStageNow : scheme.onStage;
    final name = person.name;
    return Stack(
      alignment: Alignment.center,
      children: [
        if (isNow)
          DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: scheme.stageNow.withValues(alpha: 0.35),
            ),
            child: SizedBox.square(dimension: size + 10),
          ),
        // Faded over the ring, so the ring does not show through the seat.
        Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isNow ? scheme.stageNow : scheme.stageSeat,
            border: isNow
                ? null
                : Border.all(
                    color: isDone ? scheme.stageNow : scheme.stageRing,
                    width: 2),
          ),
          child: Opacity(
            opacity: person.look == SeatLook.left ? 0.6 : 1,
            child: name == null
                ? Icon(Icons.person_outline, size: size * 0.45, color: ink)
                // The seat has a fixed size, so its letter does too.
                : Text(
                    localizedPersonName(name, rtl: rtl)
                            .trim()
                            .characters
                            .firstOrNull ??
                        '?',
                    textScaler: TextScaler.noScaling,
                    style: theme.textTheme.titleMedium?.copyWith(
                        fontSize: size * 0.37, height: 1.2, color: ink),
                  ),
          ),
        ),
        if (isDone)
          PositionedDirectional(
            bottom: reach - 4,
            end: reach - 4,
            child: DecoratedBox(
              decoration:
                  BoxDecoration(shape: BoxShape.circle, color: scheme.stageNow),
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: Icon(Icons.check,
                    key: const Key('roomSeatDone'),
                    size: 12,
                    color: scheme.onStageNow),
              ),
            ),
          ),
      ],
    );
  }
}
