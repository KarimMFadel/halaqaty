import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/core/deleted_user.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room/room_stage.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

/// The turn view: the circle and what belongs to the moment scroll together,
/// and [dock] stays fixed just above the room's bar.
class TurnLayout extends StatelessWidget {
  const TurnLayout({
    super.key,
    required this.stage,
    required this.children,
    this.dock,
  });

  final Widget stage;
  final List<Widget> children;

  /// The teacher's buttons for the moment.
  final Widget? dock;

  /// Below this height, such as over the keyboard, a fixed dock would leave
  /// no room for the content, so it scrolls at the end of it instead.
  static const _roomForDock = 260.0;

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).colorScheme.surface;
    return LayoutBuilder(builder: (context, constraints) {
      final fixed = constraints.maxHeight >= _roomForDock;
      final dock = switch (this.dock) {
        null => null,
        final dock => Padding(
            key: const Key('roomDock'),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: dock,
          ),
      };
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  stage,
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: children,
                    ),
                  ),
                  if (dock != null && !fixed) dock,
                ],
              ),
            ),
          ),
          const RoomBarLine(),
          if (dock != null && fixed) ColoredBox(color: surface, child: dock),
        ],
      );
    });
  }
}

/// The line between a room view and what stays fixed under it.
class RoomBarLine extends StatelessWidget {
  const RoomBarLine({super.key});

  @override
  Widget build(BuildContext context) =>
      Divider(height: 1, color: Theme.of(context).colorScheme.outlineVariant);
}

/// One main button, and at most one beside it.
class DockButtons extends StatelessWidget {
  const DockButtons({super.key, required this.main, this.beside});

  final Widget main;
  final Widget? beside;

  @override
  Widget build(BuildContext context) {
    final beside = this.beside;
    if (beside == null) return SizedBox(width: double.infinity, child: main);
    // Large text needs the whole row for each button.
    if (roomUsesLargeText(context)) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [main, const SizedBox(height: 8), beside],
      );
    }
    return Row(
      children: [
        Expanded(child: main),
        const SizedBox(width: 8),
        // As wide as its word: a narrow phone would break it in two.
        ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 96), child: beside),
      ],
    );
  }
}

/// The small mark on this person's own name.
class YouPill extends StatelessWidget {
  const YouPill({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: theme.colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        SessionUiLabels.you(Directionality.of(context) == TextDirection.rtl),
        style: theme.textTheme.labelSmall
            ?.copyWith(color: theme.colorScheme.onSecondaryContainer),
      ),
    );
  }
}

/// One person in the recitation order: their place, their name with anything
/// said about it, and their state or [action] at the end.
class OrderRow extends StatelessWidget {
  const OrderRow({
    super.key,
    required this.position,
    required this.positionLabel,
    required this.name,
    this.status,
    this.isCurrent = false,
    this.isMine = false,
    this.under,
    this.action,
    this.below,
    this.isLast = false,
  });

  final int position;

  /// The place in words, for the screen reader.
  final String positionLabel;

  /// Null for an erased student.
  final String? name;

  /// The turn's contract status; the chosen turn is `selected`.
  final String? status;
  final bool isCurrent;
  final bool isMine;

  /// Under the name, such as a grade.
  final Widget? under;

  /// Beside the state, or in its place on the student's own row.
  final Widget? action;

  /// Across the whole row, such as the answers to a skip request.
  final Widget? below;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final large = roomUsesLargeText(context);
    final status = switch (this.status) {
      null => null,
      final status => SessionUiLabels.entryStatus(status, rtl),
    };
    final end = [
      if (status != null && !(isMine && action != null))
        Semantics(
          container: true,
          liveRegion: isMine,
          label: status,
          child: ExcludeSemantics(
            child: Text(status,
                style: isCurrent
                    ? theme.textTheme.labelLarge
                        ?.copyWith(fontSize: 13, color: scheme.primary)
                    : theme.textTheme.bodyMedium?.copyWith(
                        fontSize: 13, color: scheme.onSurfaceVariant)),
          ),
        ),
      if (action case final action?) action,
    ];
    final badge =
        MediaQuery.textScalerOf(context).scale(28).clamp(28, 56).toDouble();
    return DecoratedBox(
      decoration: BoxDecoration(
        border: isLast
            ? null
            : Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Semantics(
                    container: true,
                    liveRegion: isMine,
                    label: positionLabel,
                    child: ExcludeSemantics(
                      child: Container(
                        width: badge,
                        height: badge,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isCurrent ? scheme.primary : scheme.softFill,
                        ),
                        child: Text('$position',
                            style: theme.textTheme.labelLarge?.copyWith(
                                height: 1.2,
                                color: isCurrent
                                    ? scheme.onPrimary
                                    : scheme.onSurface)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            PersonNameText(name,
                                style: theme.textTheme.bodyLarge
                                    ?.copyWith(fontSize: 15)),
                            if (isMine) const YouPill(),
                          ],
                        ),
                        if (under case final under?) under,
                        if (large) ...end,
                      ],
                    ),
                  ),
                  if (!large && end.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    ...end,
                  ],
                ],
              ),
              if (below case final below?) below,
            ],
          ),
        ),
      ),
    );
  }
}
