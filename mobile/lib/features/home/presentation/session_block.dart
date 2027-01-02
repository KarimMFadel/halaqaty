import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/attendance/domain/excuse_models.dart';
import 'package:halaqaty_mobile/features/home/domain/home_models.dart';
import 'package:halaqaty_mobile/features/home/presentation/home_card.dart';
import 'package:halaqaty_mobile/features/home/presentation/home_charts.dart';
import 'package:halaqaty_mobile/features/home/presentation/home_labels.dart';
import 'package:halaqaty_mobile/features/home/presentation/home_links.dart';
import 'package:halaqaty_mobile/features/home/presentation/home_menu.dart';
import 'package:halaqaty_mobile/features/home/presentation/home_now.dart';
import 'package:halaqaty_mobile/features/progress/domain/next_assignment.dart';

/// A button on the session block. Home shows at most one gold one (FR-004).
class SessionButton extends StatelessWidget {
  const SessionButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.isGold = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool isGold;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        backgroundColor: isGold ? scheme.goldAction : scheme.sessionPanel,
        foregroundColor: isGold ? scheme.onGoldAction : scheme.onSessionFill,
        side: isGold ? null : BorderSide(color: scheme.onSessionFill),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: Theme.of(context).textTheme.titleMedium,
      ),
      child: Text(label, textAlign: TextAlign.center),
    );
  }
}

/// The next session of one side: how long is left, that it is time, or that it
/// is live.
class SessionBlock extends ConsumerWidget {
  const SessionBlock({
    super.key,
    required this.session,
    required this.isStaff,
    required this.labels,
    this.preparation,
  });

  final HomeSession? session;
  final bool isStaff;
  final HomeLabels labels;

  /// What the session is waiting for.
  final Widget? Function({required bool isDue, required bool isExcused})?
      preparation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final session = this.session;
    final isUnknown = session?.state == HomeSessionState.unknown;
    final isLive = session?.state == HomeSessionState.live;
    final text = labels.text;
    final note = textTheme.homeNote?.copyWith(color: scheme.onSessionFill);
    return Semantics(
      // Read as one part, before what follows it.
      container: true,
      child: Container(
        key: const Key('homeSession'),
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
        decoration: BoxDecoration(
          color: scheme.sessionFill,
          borderRadius: BorderRadius.circular(22),
        ),
        child: DefaultTextStyle.merge(
          style: textTheme.bodyLarge
              ?.copyWith(color: scheme.onSessionFill, height: 1.35),
          child: HomeNow(
            target: session?.state == HomeSessionState.upcoming
                ? session?.startsAt
                : null,
            builder: (context, now) {
              // The next answer says so too, but it may not arrive.
              final isDue = session != null &&
                  !isLive &&
                  !isUnknown &&
                  (session.state == HomeSessionState.due ||
                      !session.startsAt.isAfter(now));
              final opensCalendar = isDue && isStaff;
              final excuse = isUnknown ? null : session?.excuse;
              final preparation = isLive
                  ? null
                  : this.preparation?.call(
                        isDue: isDue,
                        isExcused: excuse == ExcuseStatus.approved,
                      );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Not even that no session is planned.
                  if (!isUnknown)
                    Text.rich(
                      _countdown(session, isDue: isDue, now: now, note: note),
                      key: const Key('homeCountdown'),
                    ),
                  if (session != null && !isUnknown)
                    Text(
                      isLive
                          ? labels.name(session.circleName)
                          : labels.facts([
                              labels.name(session.circleName),
                              labels.sessionTime(session.startsAt, now),
                            ]),
                      style: textTheme.titleMedium
                          ?.copyWith(color: scheme.onSessionFill, height: 1.35),
                    ),
                  if (!isLive &&
                      (excuse == ExcuseStatus.pending ||
                          excuse == ExcuseStatus.approved))
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(
                        spacing: 8,
                        children: [
                          Icon(Icons.event_busy_outlined,
                              size: 20, color: scheme.onSessionFill),
                          Expanded(
                            child: Text(
                                excuse == ExcuseStatus.pending
                                    ? text('عذرك بانتظار الرد',
                                        'Your excuse awaits an answer')
                                    : text('قُبل عذرك عن هذه الجلسة',
                                        'Your excuse for this session was accepted'),
                                style: note),
                          ),
                        ],
                      ),
                    ),
                  if (isLive)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: SessionButton(
                        key: const Key('homeJoin'),
                        label: text('انضمام', 'Join'),
                        onPressed: () => joinSession(context, ref, session!,
                            isStaff: isStaff),
                      ),
                    ),
                  if (opensCalendar)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: SessionButton(
                        key: const Key('homeOpenCalendar'),
                        label: text('افتح التقويم', 'Open calendar'),
                        onPressed: () => openCalendar(context),
                      ),
                    ),
                  if (preparation != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: preparation,
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  InlineSpan _countdown(
    HomeSession? session, {
    required bool isDue,
    required DateTime now,
    required TextStyle? note,
  }) {
    final text = labels.text;
    if (session == null) {
      return _big(text('لا جلسة مقررة', 'No session is planned'));
    }
    if (session.state == HomeSessionState.live) {
      return TextSpan(children: [
        _big(text('الآن', 'Now')),
        TextSpan(text: text('  الجلسة مباشرة', '  Session is live')),
      ]);
    }
    if (isDue) {
      return TextSpan(children: [
        // Small enough to stay on one line with what follows.
        _big(text('حان الموعد', 'It is time'), size: 24),
        TextSpan(
            text: text(
                '  ولم تبدأ الجلسة بعد', '  The session has not started yet'),
            style: note),
      ]);
    }
    final left = session.startsAt.difference(now);
    final before = TextSpan(text: text('بعد  ', 'In  '));
    if (left.inMinutes < 1) {
      return TextSpan(children: [
        before,
        _big(text('أقل من دقيقة', 'less than a minute')),
      ]);
    }
    final (word, count) = left.inHours >= 48
        ? (HomeCount.day, left.inDays)
        : left.inHours >= 1
            ? (HomeCount.hour, left.inHours)
            : (HomeCount.minute, left.inMinutes);
    final noun = labels.noun(word, count);
    return TextSpan(children: [
      before,
      if (labels.hasDigits(count)) ...[
        _big('$count', size: 36),
        TextSpan(text: '  $noun'),
      ] else
        _big(noun),
    ]);
  }

  static TextSpan _big(String text, {double size = 28}) => TextSpan(
        text: text,
        style: TextStyle(
            fontSize: size,
            height: 1.15,
            fontWeight: FontWeight.w700,
            letterSpacing: 0),
      );
}

/// The panel inside the block that says what to do before the session.
class _Panel extends StatelessWidget {
  const _Panel({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(
        color: scheme.sessionPanel,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: Theme.of(context)
                .textTheme
                .titleMedium
                // Without extra space, two-digit counts stay on one line.
                ?.copyWith(
                    color: scheme.onSessionFill,
                    height: 1.35,
                    letterSpacing: 0),
          ),
          ...children,
        ],
      ),
    );
  }
}

/// What the student prepares.
class AssignmentPanel extends StatelessWidget {
  const AssignmentPanel({
    super.key,
    required this.learning,
    required this.labels,
    required this.isDue,
    required this.isExcused,
  });

  final HomeLearning learning;
  final HomeLabels labels;
  final bool isDue;

  /// The assignment is less urgent for a session that the student will miss.
  final bool isExcused;

  @override
  Widget build(BuildContext context) {
    final text = labels.text;
    final assignment = learning.assignment;
    final parts = [
      for (final MapEntry(key: part, value: open)
          in (assignment?.parts ?? const <AssignmentPart, OpenPart>{}).entries)
        labels.assigned(part, open),
    ];
    if (assignment == null || parts.isEmpty) {
      return _Panel(
        title: text('لم يُحدّد واجب بعد', 'No assignment yet'),
        children: [
          Text(text('يظهر هنا عندما يحدده معلمك',
              'It appears here when your teacher sets it')),
        ],
      );
    }
    final completes = learning.completesSurahId;
    return _Panel(
      title: parts.first,
      children: [
        for (final part in parts.skip(1)) Text(text('و$part', 'and $part')),
        if (completes != null)
          Row(
            spacing: 8,
            children: [
              const Icon(Icons.outlined_flag,
                  size: 20, color: HalaqatyColors.goldOnPanel),
              Expanded(
                child: Text(
                  text('بها تكتمل تلاوتك لسورة ${labels.surahOf(completes)}',
                      'This completes Surah ${labels.surahOf(completes)}'),
                  style: const TextStyle(
                      color: HalaqatyColors.goldOnPanel,
                      fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        // Without the words of a session the block names no circle.
        if (learning.session == null ||
            learning.session?.state == HomeSessionState.unknown)
          Text(labels.name(assignment.circleName),
              style: Theme.of(context).textTheme.homeNote?.copyWith(
                  color: Theme.of(context).colorScheme.onSessionFill)),
        if (!isDue)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: SessionButton(
              key: const Key('homeOpenAssignment'),
              label: text('افتح الواجب', 'Open assignment'),
              isGold: !isExcused,
              onPressed: () => openMyProgress(context),
            ),
          ),
      ],
    );
  }
}

/// Who has an assignment for the staff's next session.
class ReadinessPanel extends StatelessWidget {
  const ReadinessPanel({
    super.key,
    required this.readiness,
    required this.session,
    required this.labels,
    required this.showsMarks,
    required this.isDue,
  });

  final HomeReadiness readiness;
  final HomeSession session;
  final HomeLabels labels;
  final bool showsMarks;
  final bool isDue;

  /// More marks than this say less than the sentence above them.
  static const _marksAtMost = 26;

  @override
  Widget build(BuildContext context) {
    final text = labels.text;
    final (:studentCount, :withoutAssignment) = readiness;
    final ready = studentCount - withoutAssignment.length;
    final students =
        labels.count(HomeCount.student, studentCount, isObject: true);
    return _Panel(
      title: withoutAssignment.isEmpty
          ? text('كل الطلاب لهم واجب', 'Every student has an assignment')
          : text('$ready من $students لهم واجب',
              '$ready of $students ${studentCount == 1 ? 'has' : 'have'} an assignment'),
      children: [
        if (showsMarks && studentCount <= _marksAtMost)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: ReadinessMarks(total: studentCount, ready: ready),
          ),
        if (withoutAssignment.isNotEmpty)
          Text(() {
            final names = labels
                .names([for (final student in withoutAssignment) student.name]);
            return text('الباقي: $names', 'Left: $names');
          }(),
              style: Theme.of(context).textTheme.homeNote?.copyWith(
                  color: Theme.of(context).colorScheme.onSessionFill)),
        if (withoutAssignment.isNotEmpty && !isDue)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: HomeMenu(
              entries: [
                for (final student in withoutAssignment)
                  (
                    label: labels.person(student.name),
                    onOpen: () => openStudent(context, student,
                        circleId: session.circleId,
                        circleName: session.circleName),
                  ),
              ],
              builder: (context, open) => SessionButton(
                key: const Key('homeSetAssignments'),
                label: text('حدّد الواجب', 'Set assignments'),
                onPressed: open,
              ),
            ),
          ),
      ],
    );
  }
}
