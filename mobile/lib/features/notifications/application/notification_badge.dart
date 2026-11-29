import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _notificationBadgeChannel = MethodChannel('halaqaty/notification_badge');

Future<void> synchronizeNativeNotificationBadge(
  int count, {
  required bool badgeEnabled,
}) async {
  if (defaultTargetPlatform != TargetPlatform.iOS) return;
  await _notificationBadgeChannel.invokeMethod<void>(
    'setBadgeCount',
    badgeEnabled ? count : 0,
  );
}
