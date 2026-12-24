import 'dart:async';

import 'package:flutter/widgets.dart';

/// What a wait shows as it goes on (F-019 FR-036 to FR-039).
enum WaitStage {
  /// Nothing yet, so a short wait never flashes.
  blank(Duration.zero),

  /// The pale logo.
  logo(Duration(milliseconds: 300)),

  /// The pen draws, and words say what is loading.
  words(Duration(milliseconds: 600)),

  /// The words say it is taking longer.
  slow(Duration(seconds: 5)),

  /// There is a way back.
  verySlow(Duration(seconds: 15));

  const WaitStage(this.startsAt);

  final Duration startsAt;

  bool operator >=(WaitStage other) => index >= other.index;
}

/// Rebuilds its content as a wait reaches each [WaitStage].
class WaitStages extends StatefulWidget {
  const WaitStages({
    super.key,
    this.first = WaitStage.blank,
    required this.builder,
  });

  /// Where the wait starts. Later stages keep their own times.
  final WaitStage first;
  final Widget Function(BuildContext context, WaitStage stage) builder;

  @override
  State<WaitStages> createState() => _WaitStagesState();
}

class _WaitStagesState extends State<WaitStages> {
  late WaitStage _stage = widget.first;
  late final List<Timer> _timers = [
    for (final stage in WaitStage.values)
      if (stage.index > widget.first.index)
        Timer(stage.startsAt, () => setState(() => _stage = stage)),
  ];

  @override
  void initState() {
    super.initState();
    _timers; // Starts them.
  }

  @override
  void dispose() {
    for (final timer in _timers) {
      timer.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _stage);
}
