import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/home/application/home_side.dart';
import 'package:halaqaty_mobile/features/home/presentation/home_labels.dart';

/// Switches between what a person learns and what they teach. The button of
/// the hidden side says when a session is live there.
class HomeSideSwitch extends StatelessWidget {
  const HomeSideSwitch({
    super.key,
    required this.selected,
    required this.liveSides,
    required this.onSelected,
    required this.labels,
    required this.isStacked,
  });

  final HomeSide selected;
  final Set<HomeSide> liveSides;
  final ValueChanged<HomeSide> onSelected;
  final HomeLabels labels;

  /// For large text, which breaks words in two narrow buttons.
  final bool isStacked;

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        explicitChildNodes: true,
        label: labels.text('عرض الرئيسية', 'Home view'),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.neutralFill,
            borderRadius: BorderRadius.circular(14),
          ),
          child: isStacked
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final side in HomeSide.values) _button(context, side),
                  ],
                )
              : IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final side in HomeSide.values)
                        Expanded(child: _button(context, side)),
                    ],
                  ),
                ),
        ),
      );

  Widget _button(BuildContext context, HomeSide side) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isSelected = side == selected;
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: isSelected,
        inMutuallyExclusiveGroup: true,
        // The whole height answers a tap; only the shape inside it is smaller.
        child: InkWell(
          key: Key('homeSide-${side.name}'),
          borderRadius: BorderRadius.circular(14),
          onTap: () => onSelected(side),
          child: Container(
            constraints: const BoxConstraints(minHeight: 40),
            margin: const EdgeInsets.all(4),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: isSelected
                ? BoxDecoration(
                    color: scheme.surface,
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: kElevationToShadow[1],
                  )
                : null,
            child: Wrap(
              alignment: WrapAlignment.center,
              runAlignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Text(
                  switch (side) {
                    HomeSide.learning => labels.text('حفظي', 'My learning'),
                    HomeSide.circles => labels.text('حلقاتي', 'My circles'),
                  },
                  textAlign: TextAlign.center,
                  style: textTheme.titleMedium?.copyWith(
                      color: isSelected ? scheme.primary : scheme.onSurface),
                ),
                if (!isSelected && liveSides.contains(side))
                  Container(
                    key: const Key('homeHiddenSideLive'),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(
                      color: scheme.sessionFill,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      labels.text('الآن', 'Now'),
                      style: textTheme.labelMedium
                          ?.copyWith(color: scheme.onSessionFill),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
