import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/features/moderation/application/warning_providers.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/moderation_routes.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_presence.dart';

/// Opens the warnings page by itself, once for each unconfirmed warning per
/// sign-in or app start. It wraps the app's tabs and waits until nothing
/// covers them, so the page never opens over a live room.
class WarningOpener extends ConsumerStatefulWidget {
  const WarningOpener({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<WarningOpener> createState() => _WarningOpenerState();
}

class _WarningOpenerState extends ConsumerState<WarningOpener> {
  final _shownIds = <String>{};
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onShow: _reload);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  /// Finds a warning sent while the app was in the background.
  void _reload() {
    unawaited(ref.read(myWarningsProvider.notifier).reload());
  }

  void _openIfDue() {
    if (!mounted) return;
    final warnings = ref.read(myWarningsProvider).pages.lastOrNull ?? const [];
    final unshown = {
      for (final warning in warnings)
        if (warning.acknowledgedAt == null && !_shownIds.contains(warning.id))
          warning.id,
    };
    if (unshown.isEmpty) return;
    final router = GoRouter.of(context);
    final isOpen = router.routerDelegate.currentConfiguration.matches
        .any((match) => match.matchedLocation == myWarningsPath);
    if (isOpen) {
      // The open page shows every warning, also when a notice led there.
      _shownIds.addAll(unshown);
      return;
    }
    final isUncovered = ModalRoute.of(context)?.isCurrent ?? true;
    if (!isUncovered || ref.read(isInLiveRoomProvider)()) return;
    _shownIds.addAll(unshown);
    unawaited(router.push(myWarningsPath));
  }

  @override
  Widget build(BuildContext context) {
    // Built again when the warnings load and when a page over the tabs opens
    // or closes.
    ref.watch(myWarningsProvider);
    ModalRoute.isCurrentOf(context);
    WidgetsBinding.instance.addPostFrameCallback((_) => _openIfDue());
    return widget.child;
  }
}
