import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';

/// Space between the cards of Home, and between two tiles.
const homeGap = 8.0;

/// Tight line heights keep Home on one screen (FR-009).
extension HomeText on TextTheme {
  /// What a card says in one sentence.
  TextStyle? get homeSay => titleMedium?.copyWith(fontSize: 17, height: 1.35);
  TextStyle? get homeTileSay =>
      titleMedium?.copyWith(fontSize: 15, height: 1.35);

  /// Smaller words around the sentence.
  TextStyle? get homeNote =>
      bodyMedium?.copyWith(height: 1.35, letterSpacing: 0);
}

enum HomeCardTone { plain, lead, care }

/// One fact of Home: what it is about, the sentence, and what supports it. The
/// whole card opens one page, and a screen reader hears it as one button.
class HomeCard extends StatelessWidget {
  const HomeCard({
    super.key,
    this.icon,
    this.title,
    this.symbol,
    required this.says,
    this.child,
    this.onTap,
    this.tone = HomeCardTone.plain,
    this.isTile = false,
  });

  final IconData? icon;
  final String? title;

  /// Leads the card instead of [icon] and [title].
  final IconData? symbol;
  final String says;
  final Widget? child;
  final VoidCallback? onTap;
  final HomeCardTone tone;

  /// Half as wide, and as high as the tile beside it.
  final bool isTile;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final muted = textTheme.homeNote?.copyWith(color: scheme.onSurfaceVariant);
    final isLead = tone == HomeCardTone.lead;
    final content = Padding(
      padding: isTile
          ? const EdgeInsets.symmetric(horizontal: 10, vertical: 9)
          : const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title case final title?)
            Row(
              spacing: isTile ? 4 : 6,
              children: [
                Icon(icon, size: 16, color: scheme.onSurfaceVariant),
                Expanded(child: Text(title, style: muted)),
                if (onTap != null)
                  Icon(Icons.chevron_right,
                      size: isTile ? 18 : 20, color: scheme.primary),
              ],
            ),
          if (symbol case final symbol?)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Container(
                width: 44,
                height: 44,
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: scheme.softFill,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(symbol, color: scheme.onSoftFill),
              ),
            ),
          Text(
            says,
            style: (isTile ? textTheme.homeTileSay : textTheme.homeSay)
                ?.copyWith(
                    color: tone == HomeCardTone.care
                        ? scheme.care
                        : scheme.onSurface),
          ),
          if (child case final child?) isTile ? Expanded(child: child) : child,
        ],
      ),
    );
    return Material(
      color: isLead ? scheme.softFill : scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side:
            isLead ? BorderSide.none : BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: onTap == null
          ? Semantics(container: true, child: content)
          : MergeSemantics(
              child: Semantics(
                button: true,
                child: InkWell(onTap: onTap, child: content),
              ),
            ),
    );
  }
}

/// What a teacher wrote about a recitation.
class HomeQuote extends StatelessWidget {
  const HomeQuote(this.text, {super.key, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsetsDirectional.only(start: 10),
        decoration: BoxDecoration(
          border: BorderDirectional(start: BorderSide(color: color, width: 3)),
        ),
        child: Text(
          text,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.homeNote,
        ),
      );
}

/// Two small cards side by side, or one below the other for large text.
class HomeTiles extends StatelessWidget {
  const HomeTiles({super.key, required this.tiles, required this.isStacked});

  final List<Widget> tiles;
  final bool isStacked;

  @override
  Widget build(BuildContext context) => isStacked
      ? Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: homeGap,
          children: [for (final tile in tiles) IntrinsicHeight(child: tile)],
        )
      : IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: homeGap,
            children: [for (final tile in tiles) Expanded(child: tile)],
          ),
        );
}
