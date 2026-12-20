import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/features/attendance/domain/excuse_models.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/excuse_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';

/// One session in a list: its circle, status, and date, with the student's
/// excuse at the end of the date line.
class SessionCard extends StatelessWidget {
  const SessionCard({
    super.key,
    required this.icon,
    required this.circle,
    required this.status,
    required this.date,
    this.details = const [],
    this.entry,
    this.onTap,
  });

  final IconData icon;
  final Widget circle;
  final Widget status;
  final String date;

  /// Lines below the date.
  final List<Widget> details;

  /// The student's [ExcuseEntry], its own button inside the card.
  final Widget? entry;

  /// Opens the session.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final lines = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [ProgressNote(date), ...details],
    );
    return ProgressCard(
      onTap: onTap,
      child: Semantics(
        button: onTap != null,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ProgressRowIcon(icon),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: usesLargeText(context)
                    ? [circle, status, lines, if (entry != null) entry!]
                    : [
                        _line(circle, status),
                        entry == null ? lines : _line(lines, entry!),
                      ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// A long [end] wraps instead of squeezing [start] out, or goes below it
  /// where words would break.
  static Widget _line(Widget start, Widget end) => LayoutBuilder(
        builder: (context, constraints) => constraints.maxWidth <
                MediaQuery.textScalerOf(context).scale(200)
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [start, end],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  Expanded(child: start),
                  ConstrainedBox(
                    constraints:
                        BoxConstraints(maxWidth: constraints.maxWidth * 0.6),
                    child: end,
                  ),
                ],
              ),
      );
}

/// The student's way into an excuse: a small action, or the status of the
/// request once there is one.
///
/// It sits at the top of its 48x48 target, level with the date, so that the
/// target reaches down beside the next lines instead of adding a row.
class ExcuseEntry extends StatelessWidget {
  const ExcuseEntry({
    super.key,
    required this.excuse,
    required this.session,
    required this.labels,
    required this.onOpen,
    this.isBesideAttendance = false,
  });

  /// Null before the student sends one.
  final ExcuseSummary? excuse;

  /// Names the session to screen readers.
  final String session;
  final ProgressLabels labels;
  final VoidCallback onOpen;

  /// Whether the card's status is an attendance, which the excuse's own status
  /// could be mistaken for.
  final bool isBesideAttendance;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      button: true,
      hint: session,
      child: InkWell(
        onTap: onOpen,
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Align(
            alignment: AlignmentDirectional.topEnd,
            widthFactor: 1,
            heightFactor: 1,
            child: switch (excuse) {
              null => Text(
                  labels.text('اعتذار', 'Excuse'),
                  style: theme.textTheme.labelMedium
                      ?.copyWith(color: theme.colorScheme.primary),
                ),
              final excuse => ExcuseChip(
                  excuse: excuse,
                  labels: labels,
                  label: isBesideAttendance
                      ? labels.excuseBesideAttendance(excuse)
                      : null,
                ),
            },
          ),
        ),
      ),
    );
  }
}

/// Where a request stands.
class ExcuseChip extends StatelessWidget {
  const ExcuseChip({
    super.key,
    required this.excuse,
    required this.labels,
    this.label,
  });

  final ExcuseSummary excuse;
  final ProgressLabels labels;

  /// Replaces the plain status.
  final String? label;

  @override
  Widget build(BuildContext context) {
    final chip = labels.excuseChip(excuse);
    return ProgressStatusChip(
        icon: chip.icon, label: label ?? chip.label, isWaiting: chip.isWaiting);
  }
}
