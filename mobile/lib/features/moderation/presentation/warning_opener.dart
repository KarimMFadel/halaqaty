import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/features/moderation/application/warning_providers.dart';
import 'package:halaqaty_mobile/features/moderation/domain/moderation_models.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/moderation_routes.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_presence.dart';

/// Opens the warnings page by itself, once per sign-in or app start, while a
/// warning is not confirmed. It wraps the app's tabs and waits until nothing
/// covers them, so the page never opens over a live room.
class WarningOpener extends ConsumerStatefulWidget {
  const WarningOpener({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<WarningOpener> createState() => _WarningOpenerState();
}

class _WarningOpenerState extends ConsumerState<WarningOpener> {
  bool _wasShown = false;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onShow: _retryFailedLoad);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _retryFailedLoad() {
    if (ref.read(myWarningsProvider).failure == null) return;
    unawaited(ref.read(myWarningsProvider.notifier).reload());
  }

  void _openIfDue() {
    if (_wasShown || !mounted) return;
    final router = GoRouter.of(context);
    final isOpen = router.routerDelegate.currentConfiguration.matches
        .any((match) => match.matchedLocation == myWarningsPath);
    if (isOpen) {
      // A notice brought the person there first.
      _wasShown = true;
      return;
    }
    final isUncovered = ModalRoute.of(context)?.isCurrent ?? true;
    final isUnread =
        ref.read(myWarningsProvider).pages.lastOrNull?.any(_isUnconfirmed) ??
            false;
    if (!isUnread || !isUncovered || ref.read(isInLiveRoomProvider)()) return;
    _wasShown = true;
    unawaited(router.push(myWarningsPath));
  }

  static bool _isUnconfirmed(AccountWarning warning) =>
      warning.acknowledgedAt == null;

  @override
  Widget build(BuildContext context) {
    // Built again when the warnings load and when a page over the tabs opens
    // or closes.
    ref.watch(myWarningsProvider);
    ModalRoute.isCurrentOf(context);
    if (!_wasShown) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openIfDue());
    }
    return widget.child;
  }
}
