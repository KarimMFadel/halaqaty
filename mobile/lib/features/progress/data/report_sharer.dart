import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';

/// Hands a report's picture to the phone's own share list, and deletes the
/// file that this needs (F-011 FR-016). The picture is never logged.
class ReportSharer {
  /// Deletes what an earlier run of the app left behind. The phone may stop
  /// timers while another app is in front, so coming back deletes too.
  ReportSharer() {
    _lifecycle = AppLifecycleListener(onResume: _clearOld);
    _clearOld();
    _clearLater();
  }

  static const _channel = MethodChannel('halaqaty/report_share');

  /// How long the receiving app may take to read the picture.
  static const _keep = Duration(minutes: 10);

  late final AppLifecycleListener _lifecycle;
  final _timers = <Timer>{};

  /// Opens the share list. False means that it did not open; nothing tells
  /// whether the picture was then sent.
  Future<bool> share(Uint8List png) async {
    try {
      await _channel.invokeMethod<void>('share', png);
      return true;
    } on PlatformException catch (error) {
      debugPrint('Report share list did not open: ${error.code}');
      return false;
    } on MissingPluginException {
      return false;
    } finally {
      _clearLater();
    }
  }

  /// Deletes every picture now, for a person who signs out.
  Future<void> clearAll() => _clear(olderThan: Duration.zero);

  void dispose() {
    _lifecycle.dispose();
    for (final timer in _timers) {
      timer.cancel();
    }
  }

  void _clearOld() => unawaited(_clear(olderThan: _keep));

  void _clearLater() {
    late final Timer timer;
    timer = Timer(_keep, () {
      _timers.remove(timer);
      _clearOld();
    });
    _timers.add(timer);
  }

  Future<void> _clear({required Duration olderThan}) async {
    try {
      await _channel.invokeMethod<void>('clear', olderThan.inMilliseconds);
    } on PlatformException catch (error) {
      // The next start tries again.
      debugPrint('Shared reports were not deleted: ${error.code}');
    } on MissingPluginException {
      // Such a build cannot share either.
    }
  }
}

/// Lives as long as the app, so that a picture is deleted after its screen
/// closed too.
final reportSharerProvider = Provider<ReportSharer>((ref) {
  final sharer = ReportSharer();
  ref
    ..onDispose(sharer.dispose)
    ..listen(authControllerProvider.select((auth) => auth.sessionId),
        (previous, _) {
      if (previous != null) unawaited(sharer.clearAll());
    });
  return sharer;
});
