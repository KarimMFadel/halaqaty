import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';

/// Wraps a page that shows a circle's details or members, and loads both again
/// when the page opens. The kept data shows until the new data arrives.
class ReloadCircleOnOpen extends ConsumerStatefulWidget {
  const ReloadCircleOnOpen({
    super.key,
    required this.circleId,
    required this.child,
  });

  final String circleId;
  final Widget child;

  @override
  ConsumerState<ReloadCircleOnOpen> createState() => _ReloadCircleOnOpenState();
}

class _ReloadCircleOnOpenState extends ConsumerState<ReloadCircleOnOpen> {
  @override
  void initState() {
    super.initState();
    final providers = [
      circleDetailProvider(widget.circleId),
      circleMembersProvider(widget.circleId),
    ];
    // What this opening is already loading for the first time stays as it is.
    final kept = [
      for (final provider in providers)
        if (ref.exists(provider) && !ref.read(provider).isLoading) provider,
    ];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) kept.forEach(ref.invalidate);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
