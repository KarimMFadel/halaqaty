import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsService;
import 'package:halaqaty_mobile/core/text/writing_direction.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';

const moderationSpacing = 12.0;

/// A titled card of a report, warning or closure.
class ModerationCard extends StatelessWidget {
  const ModerationCard(
      {super.key, required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ProgressCard(
        margin: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Semantics(
              header: true,
              child: Text(title, style: Theme.of(context).textTheme.titleSmall),
            ),
            ...children,
          ],
        ),
      );
}

/// Text a person wrote, in the direction of its own language.
class WrittenText extends StatelessWidget {
  const WrittenText(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, textDirection: writingDirectionOf(text));
}

/// Asks once more before a decision, with [facts] about what it does. A
/// [isDestructive] decision has a button in the error color.
Future<bool> confirmModeration(
  BuildContext context, {
  required String title,
  required List<String> facts,
  required String confirmLabel,
  required String cancelLabel,
  bool isDestructive = false,
}) async {
  final isConfirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: Text(title),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [for (final fact in facts) Text(fact)],
      ),
      actions: [
        TextButton(
          key: const Key('moderationCancel'),
          onPressed: () => Navigator.pop(context, false),
          child: Text(cancelLabel),
        ),
        FilledButton(
          key: const Key('moderationConfirm'),
          style: isDestructive
              ? FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.error,
                  foregroundColor: Theme.of(context).colorScheme.onError)
              : null,
          onPressed: () => Navigator.pop(context, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return isConfirmed ?? false;
}

/// Tells a screen reader that a decision was recorded.
void announceDecision(BuildContext context, ProgressLabels labels) =>
    unawaited(SemanticsService.sendAnnouncement(
      View.of(context),
      labels.text('تم تسجيل القرار', 'Decision recorded'),
      Directionality.of(context),
    ));
