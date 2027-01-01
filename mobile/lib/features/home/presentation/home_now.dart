import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/home/application/home_clock.dart';
import 'package:halaqaty_mobile/features/home/application/home_provider.dart';

/// Rebuilds only [builder] with the server's time: each time a whole minute
/// before [target] is over, until it is reached, while Home is on screen.
class HomeNow extends ConsumerStatefulWidget {
  const HomeNow({super.key, required this.target, required this.builder});

  final DateTime? target;
  final Widget Function(BuildContext context, DateTime now) builder;

  @override
  ConsumerState<HomeNow> createState() => _HomeNowState();
}

class _HomeNowState extends ConsumerState<HomeNow> {
  Timer? _tick;

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(homeProvider.select((state) => state.receivedAt));
    final now =
        ref.read(homeProvider).serverTime(ref.read(homeStopwatchProvider)());
    _tick?.cancel();
    final left = widget.target?.difference(now) ?? Duration.zero;
    if (left > Duration.zero && ref.watch(homeVisibleProvider)) {
      final untilChange = left.inMicroseconds % Duration.microsecondsPerMinute;
      _tick = Timer(
          Duration(microseconds: untilChange + 1000), () => setState(() {}));
    }
    return widget.builder(context, now);
  }
}
