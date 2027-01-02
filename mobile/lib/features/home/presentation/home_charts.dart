import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';

// The charts carry no text of their own for a screen reader: the card that
// shows one says the same in words.

/// The most Ayahs that get a mark of their own.
const _markedAyahs = 60;

/// One mark for each Ayah of a Surah, or a bar for a long one.
class AyahMarks extends StatelessWidget {
  const AyahMarks({
    super.key,
    required this.total,
    required this.covered,
    required this.isTile,
  });

  final int total;
  final int covered;
  final bool isTile;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (total > _markedAyahs) {
      // A progress bar would otherwise read its own percentage.
      return ExcludeSemantics(
          child: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: LinearProgressIndicator(
          value: covered / total,
          minHeight: 16,
          color: scheme.primary,
          backgroundColor: scheme.neutralFill,
        ),
      ));
    }
    return SizedBox(
      height: isTile ? 24 : 28,
      child: Row(
        spacing: isTile ? 1 : 2,
        children: [
          for (var ayah = 0; ayah < total; ayah++)
            Expanded(
              child: ayah < covered
                  ? DecoratedBox(
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        borderRadius: BorderRadius.circular(isTile ? 2 : 3),
                      ),
                      child: const SizedBox.expand(),
                    )
                  : CustomPaint(
                      painter: _DashedBorder(
                        color: scheme.care,
                        radius: isTile ? 2 : 3,
                        width: isTile ? 0.8 : 1.2,
                      ),
                      child: const SizedBox.expand(),
                    ),
            ),
        ],
      ),
    );
  }
}

/// One mark for each student: filled with an assignment, dashed without.
class ReadinessMarks extends StatelessWidget {
  const ReadinessMarks({super.key, required this.total, required this.ready});

  final int total;
  final int ready;

  @override
  Widget build(BuildContext context) {
    final gold = Theme.of(context).colorScheme.goldAction;
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        for (var student = 0; student < total; student++)
          SizedBox.square(
            dimension: 18,
            child: student < ready
                ? DecoratedBox(
                    decoration:
                        BoxDecoration(color: gold, shape: BoxShape.circle))
                : const CustomPaint(
                    painter: _DashedBorder(
                      color: HalaqatyColors.goldOnPanel,
                      radius: 9,
                      width: 2,
                    ),
                  ),
          ),
      ],
    );
  }
}

class _DashedBorder extends CustomPainter {
  const _DashedBorder({
    required this.color,
    required this.radius,
    required this.width,
  });

  final Color color;
  final double radius;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    final border = Path()
      ..addRRect(RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(width / 2), Radius.circular(radius)));
    const dash = 4.0;
    const gap = 3.0;
    for (final line in border.computeMetrics()) {
      for (var at = 0.0; at < line.length; at += dash + gap) {
        canvas.drawPath(line.extractPath(at, at + dash), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) =>
      old.color != color || old.radius != radius || old.width != width;
}

/// One grade of a passage: its name, its height from 1 to 5, and its day.
typedef GradeStair = ({String grade, int level, String? date});

/// Grades of one passage as stairs: the height is the grade. The last one is
/// drawn in [color].
class GradeStairs extends StatelessWidget {
  const GradeStairs({
    super.key,
    required this.stairs,
    required this.color,
    required this.onColor,
    required this.rise,
  });

  final List<GradeStair> stairs;
  final Color color;
  final Color onColor;

  /// How much one grade adds to the height.
  final double rise;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      spacing: 4,
      children: [
        for (final (index, stair) in stairs.indexed)
          Expanded(child: () {
            final isLast = index == stairs.length - 1;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  constraints:
                      BoxConstraints(minHeight: 18 + stair.level * rise),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  decoration: BoxDecoration(
                    color: isLast ? color : scheme.neutralFill,
                    border: Border.all(color: isLast ? color : scheme.outline),
                    borderRadius:
                        const BorderRadius.vertical(top: Radius.circular(8)),
                  ),
                  child: Text(
                    stair.grade,
                    textAlign: TextAlign.center,
                    style: textTheme.titleSmall?.copyWith(
                      height: 1.25,
                      color: isLast ? onColor : scheme.onSurface,
                    ),
                  ),
                ),
                if (stair.date case final date?)
                  Text(
                    date,
                    textAlign: TextAlign.center,
                    style: textTheme.bodySmall
                        ?.copyWith(height: 1.4, color: scheme.onSurfaceVariant),
                  ),
              ],
            );
          }()),
      ],
    );
  }
}

/// One column: a number above it, [height] from 0 to 1, and [filled], the part
/// of it that is solid. A column that [isDue] is hatched, not only coloured.
typedef HomeColumn = ({
  String value,
  String? label,
  double height,
  double filled,
  bool isDue,
});

/// Columns with their numbers above and labels below. The first one is where
/// reading starts.
class HomeColumns extends StatelessWidget {
  const HomeColumns({super.key, required this.columns, required this.height});

  final List<HomeColumn> columns;

  /// The height of the tallest possible column.
  final double height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final small = Theme.of(context).textTheme.bodySmall!;
    final labelHeight =
        MediaQuery.textScalerOf(context).scale(small.fontSize!) * 1.4;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      spacing: 4,
      children: [
        for (final column in columns)
          Expanded(child: () {
            final style = small.copyWith(
              height: 1.4,
              color: column.isDue ? scheme.care : scheme.onSurfaceVariant,
              fontWeight: column.isDue ? FontWeight.w700 : null,
            );
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(column.value, style: style),
                ),
                SizedBox(
                  height:
                      math.max(column.isDue ? 9 : 3, column.height * height),
                  child: _bar(scheme, column),
                ),
                if (column.label case final label?)
                  // As high as its neighbours, so that all columns stand on one
                  // line when a label is too wide and shrinks.
                  SizedBox(
                    height: labelHeight,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(label,
                          textDirection: TextDirection.ltr, style: style),
                    ),
                  ),
              ],
            );
          }()),
      ],
    );
  }

  static Widget _bar(ColorScheme scheme, HomeColumn column) {
    const corners = BorderRadius.vertical(top: Radius.circular(5));
    if (column.isDue) {
      return ClipRRect(
        borderRadius: corners,
        child: CustomPaint(painter: _Hatching(scheme.care)),
      );
    }
    final isWhole = column.filled >= 1;
    return Container(
      alignment: Alignment.bottomCenter,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: isWhole ? scheme.primary : null,
        border: Border.all(color: isWhole ? scheme.primary : scheme.outline),
        borderRadius: corners,
      ),
      child: isWhole
          ? null
          : FractionallySizedBox(
              widthFactor: 1,
              heightFactor: column.filled,
              child: ColoredBox(color: scheme.primary),
            ),
    );
  }
}

class _Hatching extends CustomPainter {
  const _Hatching(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final lines = Paint()
      ..color = color
      ..strokeWidth = 3.5;
    for (var x = 0.0; x < size.width + size.height; x += 9) {
      canvas.drawLine(
          Offset(x, 0), Offset(x - size.height, size.height), lines);
    }
    canvas.drawRect(
        (Offset.zero & size).deflate(0.75),
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5);
  }

  @override
  bool shouldRepaint(_Hatching old) => old.color != color;
}

/// The 30 Juz', the first where reading starts, each filled by its share.
class JuzStrip extends StatelessWidget {
  const JuzStrip(this.shares, {super.key});

  /// In percent.
  final List<double> shares;

  /// Enough of a started Juz' to see.
  static const _leastShown = 0.12;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      spacing: 2,
      children: [
        for (final share in shares)
          Expanded(
            child: Container(
              height: 16,
              alignment: Alignment.bottomCenter,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: share >= 100 ? scheme.primary : null,
                border: Border.all(
                    color: share >= 100 ? scheme.primary : scheme.outline),
                borderRadius: BorderRadius.circular(3),
              ),
              child: share > 0 && share < 100
                  ? FractionallySizedBox(
                      widthFactor: 1,
                      heightFactor: math.max(share / 100, _leastShown),
                      child: ColoredBox(color: scheme.partialFill),
                    )
                  : null,
            ),
          ),
      ],
    );
  }
}
