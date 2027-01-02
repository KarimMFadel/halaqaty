import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:halaqaty_mobile/core/design/logo_pen.dart';
import 'package:halaqaty_mobile/core/design/wait_stages.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';

/// Path of the primary brand logo asset.
const String halaqatyLogoAsset = 'assets/brand/logo.svg';

/// Shows an action failure as a floating M3 SnackBar.
///
/// Soft error colors (not raw red inline text), dismissible, announced to
/// screen readers by the SnackBar itself. Field-level validation errors stay
/// inline in their forms; this is for action failures (join, load, send...).
void showHalaqatyError(BuildContext context, String message) {
  final scheme = Theme.of(context).colorScheme;
  final isRtl = Directionality.of(context) == TextDirection.rtl;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        key: const Key('halaqatyErrorSnackBar'),
        content: Text(
          message,
          style: TextStyle(color: scheme.onErrorContainer),
        ),
        backgroundColor: scheme.errorContainer,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 4),
        // One with a button stays until it is pressed unless told otherwise.
        persist: MediaQuery.accessibleNavigationOf(context),
        action: SnackBarAction(
          textColor: scheme.onErrorContainer,
          label: isRtl ? 'إغلاق' : 'Dismiss',
          // Remove immediately so a queued/replaced snackbar cannot win the
          // hide animation and make the dismiss tap appear ineffective.
          onPressed: ScaffoldMessenger.of(context).removeCurrentSnackBar,
        ),
      ),
    );
}

/// Shows the shared under-implementation notice (FR-032/FR-033).
/// Presentation-only: no navigation, controller calls, or state mutation.
void showHalaqatyUnderImplementationNotice(BuildContext context) {
  final isRtl = Directionality.of(context) == TextDirection.rtl;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        key: const Key('halaqatyUnderImplementationSnackBar'),
        content: Text(
          isRtl
              ? 'هذه الميزة قيد التنفيذ وغير متاحة حالياً.'
              : 'This feature is under implementation and is not available yet.',
        ),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 4),
        // One with a button stays until it is pressed unless told otherwise.
        persist: MediaQuery.accessibleNavigationOf(context),
        action: SnackBarAction(
          label: isRtl ? 'إغلاق' : 'Dismiss',
          onPressed: ScaffoldMessenger.of(context).removeCurrentSnackBar,
        ),
      ),
    );
}

/// What a wait is for, in Arabic and in English.
typedef WaitWords = ({String ar, String en});

/// The logo drawn by a pen while a page loads, with words that say what is
/// loading and, on a long wait, a way back (F-019 FR-034 to FR-039).
class HalaqatyLoading extends StatefulWidget {
  const HalaqatyLoading({
    super.key,
    required this.words,
    this.offersWayBack = true,
  });

  final WaitWords words;

  /// False for a part of a page or a dialog, which have their own way out.
  final bool offersWayBack;

  @override
  State<HalaqatyLoading> createState() => _HalaqatyLoadingState();
}

class _HalaqatyLoadingState extends State<HalaqatyLoading> {
  late final bool _continues = LogoPen.continuesLastWait();

  @override
  Widget build(BuildContext context) => WaitStages(
        first: _continues ? WaitStage.words : WaitStage.blank,
        builder: (context, stage) {
          final isRtl = Directionality.of(context) == TextDirection.rtl;
          final words = switch (stage) {
            WaitStage.verySlow when _canGoBack(context) => isRtl
                ? 'ما زلنا نحاول. يمكنك الانتظار أو الرجوع.'
                : 'Still trying. You can wait or go back.',
            WaitStage.slow || WaitStage.verySlow => isRtl
                ? 'يستغرق التحميل وقتًا أطول من المعتاد...'
                : 'This is taking longer than usual...',
            _ => isRtl ? widget.words.ar : widget.words.en,
          };
          return Center(
            // Large text scrolls instead of overflowing a small space.
            child: SingleChildScrollView(
              primary: false,
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (stage >= WaitStage.logo)
                    _FadeIn(
                      isNeeded: !_continues && !LogoPen.isStill(context),
                      child: LogoPen(
                        size: 72,
                        colors: LogoPenColors.page(Theme.of(context)),
                        startAfter:
                            WaitStage.words.startsAt - WaitStage.logo.startsAt,
                        startsComplete: _continues,
                      ),
                    )
                  else
                    const SizedBox.square(dimension: 72),
                  const SizedBox(height: 16),
                  WaitText(words, isShown: stage >= WaitStage.words),
                  if (stage == WaitStage.verySlow && _canGoBack(context)) ...[
                    const SizedBox(height: 16),
                    OutlinedButton(
                      key: const Key('loadingGoBack'),
                      onPressed: () => Navigator.of(context).maybePop(),
                      child: Text(isRtl ? 'رجوع' : 'Go back'),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      );

  bool _canGoBack(BuildContext context) =>
      widget.offersWayBack && (Navigator.maybeOf(context)?.canPop() ?? false);
}

class _FadeIn extends StatelessWidget {
  const _FadeIn({required this.isNeeded, required this.child});

  final bool isNeeded;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: isNeeded ? 0 : 1, end: 1),
        duration: const Duration(milliseconds: 200),
        builder: (context, opacity, child) =>
            Opacity(opacity: opacity, child: child),
        child: child,
      );
}

/// Words under the logo, announced when they appear and when they change.
/// They hold their place before they show, so nothing moves.
class WaitText extends StatelessWidget {
  const WaitText(this.words, {super.key, required this.isShown});

  final String words;
  final bool isShown;

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        liveRegion: isShown,
        child: Visibility(
          visible: isShown,
          maintainState: true,
          maintainAnimation: true,
          maintainSize: true,
          child: Text(
            words,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ),
      );
}

/// The Halaqaty Andalusian courtyard mark.
class HalaqatyLogo extends StatelessWidget {
  const HalaqatyLogo({super.key, this.size = 64, this.monochrome = false});

  /// Logical size (width and height) of the logo.
  final double size;

  /// Whether to use the monochrome variant (for empty states/tinting).
  final bool monochrome;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: Directionality.of(context) == TextDirection.rtl
          ? 'حِلْقَتي'
          : 'Halaqaty',
      image: true,
      child: SvgPicture.asset(
        monochrome
            ? 'assets/brand/logo_monochrome.svg'
            : Theme.of(context).brightness == Brightness.dark
                ? 'assets/brand/logo_dark.svg'
                : halaqatyLogoAsset,
        width: size,
        height: size,
        fit: BoxFit.contain,
        // The monochrome asset is single-currentColor; tint it from the
        // scheme so it stays legible in both themes.
        colorFilter: monochrome
            ? ColorFilter.mode(
                Theme.of(context).colorScheme.onSurfaceVariant,
                BlendMode.srcIn,
              )
            : null,
      ),
    );
  }
}

/// Soft square tile that leads a row or a header, with an icon or an initial.
class HalaqatyBadge extends StatelessWidget {
  const HalaqatyBadge.icon(IconData this.icon, {super.key}) : name = null;

  /// Shows the first character of [name], or a question mark without a name.
  const HalaqatyBadge.initial(String this.name, {super.key}) : icon = null;

  final IconData? icon;
  final String? name;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.softFill,
        borderRadius: BorderRadius.circular(12),
      ),
      child: SizedBox.square(
        dimension: 40,
        child: Center(
            child: switch (name) {
          null => Icon(icon, color: scheme.onSoftFill),
          // The tile has a fixed size, so a scaled letter would be cut off.
          final name => MediaQuery.withNoTextScaling(
              child: Text(
                name.characters.firstOrNull ?? '?',
                style: theme.textTheme.titleMedium
                    ?.copyWith(color: scheme.onSoftFill),
              ),
            ),
        }),
      ),
    );
  }
}

/// Section title with optional trailing action, per DESIGN.md type scale.
class SectionHeader extends StatelessWidget {
  const SectionHeader({super.key, required this.title, this.action});

  /// Section title text (already localized by the caller).
  final String title;

  /// Optional trailing action (e.g. "See all").
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      // With very large text the action moves below the title.
      child: OverflowBar(
        alignment: MainAxisAlignment.spaceBetween,
        spacing: 8,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          if (action != null) action!,
        ],
      ),
    );
  }
}

/// Branded empty state: monochrome logo mark, title, and a hint.
class EmptyStateCard extends StatelessWidget {
  const EmptyStateCard({
    super.key,
    required this.title,
    required this.hint,
  });

  /// What is empty (e.g. "No circles yet").
  final String title;

  /// What to do next (e.g. "Discover public circles").
  final String hint;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            HalaqatyLogo(size: 72, monochrome: true),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              hint,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}
