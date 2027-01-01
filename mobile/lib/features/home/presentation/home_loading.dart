import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/home/presentation/home_card.dart';
import 'package:halaqaty_mobile/features/home/presentation/home_labels.dart';

/// Shapes of the loaded page, so that nothing jumps when the data arrives.
class HomeLoading extends StatefulWidget {
  const HomeLoading({super.key, required this.labels});

  final HomeLabels labels;

  @override
  State<HomeLoading> createState() => _HomeLoadingState();
}

class _HomeLoadingState extends State<HomeLoading>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1200));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _pulse.stop();
    } else if (!_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.neutralFill;
    Widget shape(double height) => Container(
          height: height,
          decoration: BoxDecoration(
              color: color, borderRadius: BorderRadius.circular(18)),
        );
    return Semantics(
      key: const Key('homeLoading'),
      liveRegion: true,
      container: true,
      label: widget.labels.text('جارٍ التحميل', 'Loading'),
      child: FadeTransition(
        opacity: _pulse.drive(Tween(begin: 0.75, end: 0.4)),
        child: Column(
          spacing: homeGap,
          children: [
            shape(240),
            shape(116),
            Row(spacing: homeGap, children: [
              for (var tile = 0; tile < 2; tile++) Expanded(child: shape(140)),
            ]),
          ],
        ),
      ),
    );
  }
}

/// The first load failed, so there is nothing else to show.
class HomeLoadError extends StatelessWidget {
  const HomeLoadError({super.key, required this.labels, required this.onRetry});

  final HomeLabels labels;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        key: const Key('homeLoadError'),
        constraints: const BoxConstraints(minHeight: 300),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: scheme.surface,
          border: Border.all(color: scheme.outlineVariant),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            const Icon(Icons.wifi_off, size: 20),
            Text(
              labels.text('تعذّر تحميل الرئيسية', 'Home could not load'),
              textAlign: TextAlign.center,
              style: textTheme.homeSay,
            ),
            Text(
              labels.text('تحقق من الاتصال، ثم حاول مرة أخرى.',
                  'Check your connection, then try again.'),
              textAlign: TextAlign.center,
              style:
                  textTheme.homeNote?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox.shrink(),
            FilledButton(
              key: const Key('homeRetry'),
              onPressed: onRetry,
              style: FilledButton.styleFrom(
                textStyle: textTheme.titleMedium,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              child: Text(labels.text('إعادة المحاولة', 'Try again')),
            ),
          ],
        ),
      ),
    );
  }
}

/// The last load failed, and what was loaded before still shows.
class HomeOutdated extends StatelessWidget {
  const HomeOutdated({super.key, required this.labels});

  final HomeLabels labels;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Semantics(
      liveRegion: true,
      container: true,
      child: Padding(
        key: const Key('homeOutdated'),
        padding: const EdgeInsets.only(bottom: homeGap),
        child: Row(
          spacing: 8,
          children: [
            Icon(Icons.wifi_off, size: 16, color: color),
            Expanded(
              child: Text(
                labels.text('قد لا تكون هذه البيانات محدّثة',
                    'This may be out of date'),
                style: Theme.of(context)
                    .textTheme
                    .homeNote
                    ?.copyWith(color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
