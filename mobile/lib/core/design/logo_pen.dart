import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';

/// How long the pen takes to draw the logo (F-019 FR-034).
const logoDrawingTime = Duration(milliseconds: 1350);

/// How long one gold point swells and settles while the logo rests.
const _pointTurn = Duration(milliseconds: 1200);

/// Two waits closer than this are one to the person watching (FR-037).
const _sameWaitGap = Duration(seconds: 2);

/// From this size the pen has a visible tip and the points swell less.
const _largeLogo = 96.0;

/// The colours of `logo.svg` and `logo_dark.svg`, and the pale logo the pen
/// starts from. The pale ones are solid, because see-through shapes would
/// darken where they overlap.
@immutable
class LogoPenColors {
  LogoPenColors._(this.mark, this.gold, Color background, double strength)
      : paleMark = Color.lerp(background, mark, strength)!,
        paleGold = Color.lerp(background, gold, strength)!;

  /// On the page background of [theme].
  factory LogoPenColors.page(
          ThemeData theme) =>
      theme.brightness == Brightness.dark
          ? LogoPenColors._(
              _darkMark, _darkGold, theme.scaffoldBackgroundColor, 0.32)
          : LogoPenColors._(
              _lightMark, _lightGold, theme.scaffoldBackgroundColor, 0.28);

  /// On a seat of the live room, which is dark in both themes.
  factory LogoPenColors.seat(ColorScheme scheme) =>
      LogoPenColors._(_darkMark, _darkGold, scheme.stageSeat, 0.35);

  static const _lightMark = Color(0xFF075039);
  static const _lightGold = Color(0xFFB18B43);
  static const _darkMark = Color(0xFF75CE8D);
  static const _darkGold = Color(0xFFD7B36B);

  final Color mark;
  final Color gold;
  final Color paleMark;
  final Color paleGold;

  @override
  bool operator ==(Object other) =>
      other is LogoPenColors &&
      other.mark == mark &&
      other.gold == gold &&
      other.paleMark == paleMark &&
      other.paleGold == paleGold;

  @override
  int get hashCode => Object.hash(mark, gold, paleMark, paleGold);
}

/// The logo drawn once by a pen, then resting while its gold points swell in
/// turn. With "remove animations" it is complete and still.
class LogoPen extends StatefulWidget {
  const LogoPen({
    super.key,
    required this.size,
    required this.colors,
    this.startAfter = Duration.zero,
    this.startsComplete = false,
  });

  /// Logical width and height.
  final double size;
  final LogoPenColors colors;

  /// How long the pale logo shows before the pen starts.
  final Duration startAfter;

  /// Skips the drawing, for a wait that follows another one.
  final bool startsComplete;

  /// Whether motion is off for this person.
  static bool isStill(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context) ||
      MediaQuery.accessibleNavigationOf(context);

  static Duration? _lastDrawnAt;

  /// Whether another logo was being drawn a moment ago, so this wait
  /// continues it.
  static bool continuesLastWait() {
    final last = _lastDrawnAt;
    // The first widget of the app is built outside any frame.
    if (last == null ||
        SchedulerBinding.instance.schedulerPhase == SchedulerPhase.idle) {
      return false;
    }
    final gap = SchedulerBinding.instance.currentFrameTimeStamp - last;
    return gap >= Duration.zero && gap < _sameWaitGap;
  }

  /// Makes the next wait a first one.
  @visibleForTesting
  static void forgetLastWait() => _lastDrawnAt = null;

  @override
  State<LogoPen> createState() => _LogoPenState();
}

class _LogoPenState extends State<LogoPen> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_onTick);
  late final _time = ValueNotifier<Duration>(
      widget.startsComplete ? logoDrawingTime : -widget.startAfter);
  late Duration _startedAt = _time.value;
  ui.Image? _finished;
  bool _isPreparingFinished = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isStill = LogoPen.isStill(context);
    if (isStill) {
      _ticker.stop();
      // Moving again rests; it does not draw the logo a second time.
      if (_time.value >= Duration.zero) _startedAt = logoDrawingTime;
    } else if (!_ticker.isActive) {
      unawaited(_ticker.start());
    }
    _dropFinished();
  }

  @override
  void didUpdateWidget(LogoPen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.size != widget.size || oldWidget.colors != widget.colors) {
      _dropFinished();
    }
  }

  @override
  void deactivate() {
    // A still logo has no ticks to say when it was last seen.
    if (LogoPen.isStill(context) &&
        SchedulerBinding.instance.schedulerPhase != SchedulerPhase.idle) {
      LogoPen._lastDrawnAt = SchedulerBinding.instance.currentFrameTimeStamp;
    }
    super.deactivate();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _time.dispose();
    _finished?.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed) {
    _time.value = _startedAt + elapsed;
    if (_time.value >= Duration.zero) {
      LogoPen._lastDrawnAt = SchedulerBinding.instance.currentFrameTimeStamp;
    }
    if (_time.value >= logoDrawingTime) unawaited(_prepareFinished());
  }

  void _dropFinished() {
    _finished?.dispose();
    _finished = null;
  }

  /// Keeps the finished logo as one picture, so a long wait repaints only the
  /// gold points. Until it is ready, or if it fails, the shapes are painted.
  Future<void> _prepareFinished() async {
    if (_finished != null || _isPreparingFinished) return;
    _isPreparingFinished = true;
    final (size, colors) = (widget.size, widget.colors);
    final pixels = (size * MediaQuery.devicePixelRatioOf(context)).ceil();
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(pixels / 100);
    _paintFinished(canvas, colors);
    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(pixels, pixels);
      _isPreparingFinished = false;
      if (!mounted || size != widget.size || colors != widget.colors) {
        image.dispose();
        return;
      }
      setState(() => _finished = image);
    } catch (error) {
      // Not tried again: painting the shapes still works.
      debugPrint('Logo picture failed: ${error.runtimeType}');
    } finally {
      picture.dispose();
    }
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size.square(widget.size),
            painter: LogoPenPainter(
              time: _time,
              colors: widget.colors,
              isStill: LogoPen.isStill(context),
              finished: _finished,
            ),
          ),
        ),
      );
}

/// Paints the logo as it looks at [time]. A negative time is the pale logo
/// before the pen starts.
class LogoPenPainter extends CustomPainter {
  LogoPenPainter({
    required this.time,
    required this.colors,
    this.isStill = false,
    this.finished,
  }) : super(repaint: isStill ? null : time);

  final ValueListenable<Duration> time;
  final LogoPenColors colors;
  final bool isStill;

  /// The finished logo as a picture, once it is ready.
  final ui.Image? finished;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(size.width / 100);
    final now = time.value;
    if (isStill) {
      _paintFinished(canvas, colors);
    } else if (now < Duration.zero) {
      _paintPale(canvas, colors);
    } else if (now < logoDrawingTime) {
      _paintPale(canvas, colors);
      _paintDrawing(canvas, size, _share(now, logoDrawingTime));
    } else {
      if (finished case final image?) {
        canvas.drawImageRect(
          image,
          Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
          const Rect.fromLTWH(0, 0, 100, 100),
          Paint()..filterQuality = FilterQuality.low,
        );
      } else {
        _paintFinished(canvas, colors);
      }
      _paintSwell(canvas, size, _share(now - logoDrawingTime, _pointTurn));
    }
    canvas.restore();
  }

  void _paintDrawing(Canvas canvas, Size size, double progress) {
    final ink = Paint()..color = colors.mark;
    Offset? tip;
    for (final stroke in _strokes) {
      if (progress <= stroke.start) {
        // Between two strokes the pen glides; it never jumps.
        if (stroke.previousEnd case final from? when progress > stroke.glide) {
          final share = _between(progress, stroke.glide, stroke.start);
          tip = Offset.lerp(
              from, stroke.part.tipAt(0), share * share * (3 - 2 * share));
        }
        break;
      }
      final share = _between(progress, stroke.start, stroke.end);
      if (share >= 1) {
        canvas.drawPath(stroke.part.shape, ink);
      } else {
        canvas
          ..save()
          ..clipPath(stroke.part.shape)
          ..drawPath(
            stroke.part.line.extractPath(0, stroke.part.line.length * share),
            Paint()
              ..color = colors.mark
              ..style = PaintingStyle.stroke
              ..strokeWidth = stroke.part.width,
          )
          ..restore();
      }
      tip = share < 1 || progress < _strokesShare
          ? stroke.part.tipAt(share)
          : null;
    }
    // The tip has the shape of the gold points, so the pen seems to leave
    // them behind.
    if (tip != null && size.width >= _largeLogo) {
      canvas.drawPath(_points.first.shape.shift(tip - _points.first.center),
          Paint()..color = colors.gold);
    }
    for (final (index, point) in _pointOrder.indexed) {
      final share = Curves.easeInOutQuad.transform(
          _between(progress, 0.86 + index * 0.035, 0.93 + index * 0.035));
      if (share > 0) {
        _paintPoint(canvas, point, alpha: share, scale: 0.5 + 0.5 * share);
      }
    }
  }

  void _paintSwell(Canvas canvas, Size size, double turns) {
    final point = _pointOrder[turns.floor() % _pointOrder.length];
    final swell = math.pow(math.sin(math.pi * (turns % 1)), 2).toDouble();
    final isLarge = size.width >= _largeLogo;
    _paintPoint(canvas, point,
        alpha: (isLarge ? 0.35 : 0.5) * swell,
        scale: 1 + (isLarge ? 0.8 : 0.9) * swell);
    _paintPoint(canvas, point,
        alpha: 1, scale: 1 + (isLarge ? 0.35 : 0.7) * swell);
  }

  void _paintPoint(Canvas canvas, _GoldPoint point,
      {required double alpha, required double scale}) {
    canvas
      ..save()
      ..translate(point.center.dx, point.center.dy)
      ..scale(scale)
      ..translate(-point.center.dx, -point.center.dy)
      ..drawPath(
          point.shape, Paint()..color = colors.gold.withValues(alpha: alpha))
      ..restore();
  }

  @override
  bool shouldRepaint(LogoPenPainter oldDelegate) =>
      oldDelegate.colors != colors ||
      oldDelegate.isStill != isStill ||
      oldDelegate.finished != finished;
}

double _share(Duration part, Duration whole) =>
    part.inMicroseconds / whole.inMicroseconds;

double _between(double value, double from, double to) =>
    ((value - from) / (to - from)).clamp(0.0, 1.0);

void _paintPale(Canvas canvas, LogoPenColors colors) =>
    _paintAll(canvas, colors.paleMark, colors.paleGold);

/// The pale logo stays underneath, so its soft edges do not shift when the
/// drawing ends.
void _paintFinished(Canvas canvas, LogoPenColors colors) {
  _paintPale(canvas, colors);
  _paintAll(canvas, colors.mark, colors.gold);
}

void _paintAll(Canvas canvas, Color mark, Color gold) {
  for (final part in _parts) {
    canvas.drawPath(part.shape, Paint()..color = mark);
  }
  for (final point in _points) {
    canvas.drawPath(point.shape, Paint()..color = gold);
  }
}

/// The logo's shapes in a 100 by 100 square, exactly as in `logo.svg`. The two
/// edges of each shape run in the pen's direction; the pen follows the line
/// between them.
const _partData = [
  (
    'M50 5 C44 17 17 19 18 42 C20 37 24 36 25 36 C26 25 43 24 50 14 C57 24 74 25 75 36 C76 36 80 37 82 42 C83 19 56 17 50 5 Z',
    'M82 42 C83 19 56 17 50 5 C44 17 17 19 18 42',
    'M75 36 C74 25 57 24 50 14 C43 24 26 25 25 36',
  ),
  (
    'M39 23 C37 36 14 35 11 51 C10 57 10 62 12 66 C14 52 28 49 36 42 C41 38 44 30 44 23 Z',
    'M39 23 C37 36 14 35 11 51 C10 57 10 62 12 66',
    'M44 23 C44 30 41 38 36 42 C28 49 14 52 12 66',
  ),
  (
    'M61 23 C63 36 86 35 89 51 C90 57 90 62 88 66 C86 52 72 49 64 42 C59 38 56 30 56 23 Z',
    'M61 23 C63 36 86 35 89 51 C90 57 90 62 88 66',
    'M56 23 C56 30 59 38 64 42 C72 49 86 52 88 66',
  ),
  (
    'M30 46 C29 57 9 61 9 77 L9 90 L15 86 L15 77 C15 65 35 60 36 46 Z',
    'M30 46 C29 57 9 61 9 77 L9 90',
    'M36 46 C35 60 15 65 15 77 L15 86',
  ),
  (
    'M70 46 C71 57 91 61 91 77 L91 90 L85 86 L85 77 C85 65 65 60 64 46 Z',
    'M70 46 C71 57 91 61 91 77 L91 90',
    'M64 46 C65 60 85 65 85 77 L85 86',
  ),
  (
    'M22 69 C19 73 18 77 18 82 L18 87 L23 90 Z',
    'M22 69 C19 73 18 77 18 82 L18 87',
    'M22 69 L23 90',
  ),
  (
    'M78 69 C81 73 82 77 82 82 L82 87 L77 90 Z',
    'M78 69 C81 73 82 77 82 82 L82 87',
    'M78 69 L77 90',
  ),
  (
    'M28 79 C31 76 36 75 40 75 L40 79 C36 79 32 80 30 82 Z',
    'M40 75 C36 75 31 76 28 79',
    'M40 79 C36 79 32 80 30 82',
  ),
  (
    'M43 74 C48 73 52 73 57 74 L57 78 C52 77 48 77 43 78 Z',
    'M57 74 C52 73 48 73 43 74',
    'M57 78 C52 77 48 77 43 78',
  ),
  (
    'M60 75 C64 75 69 76 72 79 L70 82 C68 80 64 79 60 79 Z',
    'M72 79 C69 76 64 75 60 75',
    'M70 82 C68 80 64 79 60 79',
  ),
  (
    'M25 81 C25 87 29 89 36 91 L36 86 C30 85 27 83 25 81 Z',
    'M25 81 C25 87 29 89 36 91',
    'M25 81 C27 83 30 85 36 86',
  ),
  (
    'M39 87 C46 89 54 89 61 87 L61 93 C54 95 46 95 39 93 Z',
    'M39 93 C46 95 54 95 61 93',
    'M39 87 C46 89 54 89 61 87',
  ),
  (
    'M64 86 C70 85 73 83 75 81 C75 87 71 89 64 91 Z',
    'M64 91 C71 89 75 87 75 81',
    'M64 86 C70 85 73 83 75 81',
  ),
];

/// The gold points: top, right, left.
final _points = [
  _GoldPoint(_path('M50 18 L53 22 L50 26 L47 22 Z'), const Offset(50, 22)),
  _GoldPoint(_path('M85 88 L88 91 L85 94 L82 91 Z'), const Offset(85, 91)),
  _GoldPoint(_path('M15 88 L18 91 L15 94 L12 91 Z'), const Offset(15, 91)),
];

/// The points appear and swell from right to left.
final _pointOrder = [_points[1], _points[0], _points[2]];

final _parts = [
  for (final (shape, edge, otherEdge) in _partData)
    _LogoPart.between(shape, edge, otherEdge),
];

/// The arch from right to left, the right side, the left side, then once round
/// the ring, so the circle closes last.
const _strokeOrder = [0, 2, 4, 6, 1, 3, 5, 10, 11, 12, 9, 8, 7];

/// The part of the drawing that belongs to the strokes; the points follow.
const _strokesShare = 0.88;

final _strokes = _planStrokes();

/// Gives longer strokes and glides more of the time.
List<_Stroke> _planStrokes() {
  final plan = <({_LogoPart part, double glide, double start, double end})>[];
  var at = 0.0;
  Offset? previousEnd;
  for (final index in _strokeOrder) {
    final part = _parts[index];
    final gap =
        previousEnd == null ? null : (part.tipAt(0) - previousEnd).distance;
    final glide =
        gap == null ? 0.0 : math.max(gap > 15 ? 40.0 : 0.0, 6 + gap * 0.35);
    final end = at + glide + 9 + part.line.length;
    plan.add((part: part, glide: at, start: at + glide, end: end));
    at = end;
    previousEnd = part.tipAt(1);
  }
  double share(double value) => value / at * _strokesShare;
  return [
    for (final (index, step) in plan.indexed)
      _Stroke(
        part: step.part,
        previousEnd: index == 0 ? null : plan[index - 1].part.tipAt(1),
        glide: share(step.glide),
        start: share(step.start),
        end: share(step.end),
      ),
  ];
}

class _GoldPoint {
  const _GoldPoint(this.shape, this.center);

  final Path shape;
  final Offset center;
}

/// One stroke of the pen. [glide], [start], and [end] are shares of the
/// drawing time; from [glide] to [start] the pen comes from [previousEnd].
class _Stroke {
  const _Stroke({
    required this.part,
    required this.previousEnd,
    required this.glide,
    required this.start,
    required this.end,
  });

  final _LogoPart part;
  final Offset? previousEnd;
  final double glide;
  final double start;
  final double end;
}

class _LogoPart {
  const _LogoPart(this.shape, this.line, this.width);

  factory _LogoPart.between(String shape, String edge, String otherEdge) {
    final (one, other) = (_sample(edge), _sample(otherEdge));
    final middle = [
      for (var i = 0; i < one.length; i++) (one[i] + other[i]) / 2
    ];
    var width = 0.0;
    for (var i = 0; i < one.length; i++) {
      width = math.max(width, (one[i] - other[i]).distance);
    }
    final line = [
      _beyond(middle[1], middle.first),
      ...middle,
      _beyond(middle[middle.length - 2], middle.last),
    ];
    return _LogoPart(
      _path(shape),
      (Path()..addPolygon(line, false)).computeMetrics().single,
      // Wide enough to reach the corners; the shape itself cuts it to size.
      width * 1.35,
    );
  }

  final Path shape;

  /// The middle line the pen follows.
  final ui.PathMetric line;
  final double width;

  Offset tipAt(double share) =>
      line.getTangentForOffset(line.length * share)!.position;

  static List<Offset> _sample(String edge) {
    final metric = _path(edge).computeMetrics().single;
    return [
      for (var i = 0; i <= 40; i++)
        metric.getTangentForOffset(metric.length * i / 40)!.position,
    ];
  }

  /// A little past [end], so the ends of the shape are covered too.
  static Offset _beyond(Offset before, Offset end) {
    final step = end - before;
    return end + step / math.max(step.distance, 0.001) * 3;
  }
}

/// Reads the four absolute commands the logo uses: M, C, L, and Z.
Path _path(String data) {
  final path = Path();
  for (final match in RegExp(r'([MCLZ])([^MCLZ]*)').allMatches(data)) {
    final n = [
      for (final number in match[2]!.trim().split(' '))
        if (number.isNotEmpty) double.parse(number),
    ];
    switch (match[1]) {
      case 'M':
        path.moveTo(n[0], n[1]);
      case 'L':
        path.lineTo(n[0], n[1]);
      case 'C':
        for (var i = 0; i < n.length; i += 6) {
          path.cubicTo(n[i], n[i + 1], n[i + 2], n[i + 3], n[i + 4], n[i + 5]);
        }
      case 'Z':
        path.close();
    }
  }
  return path;
}
