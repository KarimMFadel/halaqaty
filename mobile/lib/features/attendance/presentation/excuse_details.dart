import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/attendance/application/excuse_providers.dart';
import 'package:halaqaty_mobile/features/attendance/domain/excuse_models.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/excuse_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';

/// Space between the parts of an excuse screen.
const excuseSpacing = 12.0;

/// Loads one request and lays out its parts.
///
/// Another open screen may already hold the request, such as when a second
/// notice arrives about it. Then this one shows it and loads it again.
class ExcuseRequestSliver extends ConsumerStatefulWidget {
  const ExcuseRequestSliver({
    super.key,
    required this.lookup,
    required this.labels,
    required this.partsOf,
  });

  final ExcuseLookup lookup;
  final ProgressLabels labels;

  /// Null means that the student has no request for the session.
  final List<Widget> Function(ExcuseRequest? request) partsOf;

  @override
  ConsumerState<ExcuseRequestSliver> createState() =>
      _ExcuseRequestSliverState();
}

class _ExcuseRequestSliverState extends ConsumerState<ExcuseRequestSliver> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final provider = excuseRequestProvider(widget.lookup);
      // A request first asked for here is still loading.
      if (!ref.read(provider).isLoading) ref.read(provider.notifier).reload();
    });
  }

  @override
  Widget build(BuildContext context) {
    final ExcuseRequestSliver(:lookup, :labels, :partsOf) = widget;
    final provider = excuseRequestProvider(lookup);
    final state = ref.watch(provider);
    final controller = ref.watch(provider.notifier);
    return ProgressLoadSliver(
      key: ValueKey(provider),
      words: const (ar: 'جارٍ تحميل العذر...', en: 'Loading the excuse...'),
      state: state,
      labels: labels,
      onRetry: controller.load,
      builder: (pages) => SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: excuseSpacing,
          children: [
            if (state.failure != null)
              ProgressRefreshFailed(
                message: labels.text(
                    'تعذر تحديث العذر.', 'Could not refresh the excuse.'),
                labels: labels,
                onRetry: controller.reload,
              ),
            ...partsOf(pages.last),
          ],
        ),
      ),
    );
  }
}

/// The private reason, when it was sent, and who can read it.
class ExcuseReasonCard extends StatelessWidget {
  const ExcuseReasonCard({
    super.key,
    required this.request,
    required this.privacy,
    required this.labels,
  });

  final ExcuseRequest request;
  final String privacy;
  final ProgressLabels labels;

  @override
  Widget build(BuildContext context) => ProgressCard(
        margin: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Text(labels.reasonTitle,
                style: Theme.of(context).textTheme.titleSmall),
            Text(
              labels.reasonOf(request),
              textDirection: _directionOf(labels.reasonOf(request)),
            ),
            ProgressNote('${labels.text('أُرسل', 'Sent')}: '
                '${labels.dateTime(request.submittedAt)}'),
            ExcusePrivacyNote(privacy),
          ],
        ),
      );
}

/// The direction of the language a person wrote in, which can differ from the
/// app's. Null without letters.
TextDirection? _directionOf(String text) {
  final letter = RegExp(r'\p{L}', unicode: true).stringMatch(text);
  if (letter == null) return null;
  final isArabic = RegExp(r'\p{Script=Arabic}', unicode: true).hasMatch(letter);
  return isArabic ? TextDirection.rtl : TextDirection.ltr;
}

/// Says who can read the reason.
class ExcusePrivacyNote extends StatelessWidget {
  const ExcusePrivacyNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Icon(Icons.lock_outline,
              size: 16,
              applyTextScaling: true,
              color: Theme.of(context).colorScheme.onSurfaceVariant),
          Expanded(child: ProgressNote(text)),
        ],
      );
}

/// Every decision on a request, newest first. Takes no space without one.
class ExcuseDecisions extends StatelessWidget {
  const ExcuseDecisions(
      {super.key, required this.decisions, required this.labels});

  final List<ExcuseDecision> decisions;
  final ProgressLabels labels;

  @override
  Widget build(BuildContext context) {
    if (decisions.isEmpty) return const SizedBox.shrink();
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Text(labels.text('القرارات', 'Decisions'), style: text.titleSmall),
        for (final decision in decisions)
          MergeSemantics(
            child: ProgressCard(
              margin: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 4,
                children: [
                  Text(labels.excuseStatus(decision.decision),
                      style: text.titleSmall),
                  ProgressNote(labels.facts([
                    labels.person(decision.decidedByName),
                    labels.dateTime(decision.decidedAt),
                  ])),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Why a send or a decision failed, read out when it appears.
class ExcuseFailureNote extends StatelessWidget {
  const ExcuseFailureNote(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: Text(
          message,
          key: const Key('excuseFailure'),
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      );
}
