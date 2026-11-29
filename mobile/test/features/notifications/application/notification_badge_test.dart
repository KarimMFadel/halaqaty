import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/notifications/application/notification_badge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('halaqaty/notification_badge');
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  test('sends the exact enabled count on iOS', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;

    await synchronizeNativeNotificationBadge(7, badgeEnabled: true);

    expect(calls.single.method, 'setBadgeCount');
    expect(calls.single.arguments, 7);
  });

  test('clears the native badge when badge permission is disabled', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;

    await synchronizeNativeNotificationBadge(7, badgeEnabled: false);

    expect(calls.single.arguments, 0);
  });

  test('leaves unsupported platforms to the in-app count', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;

    await synchronizeNativeNotificationBadge(7, badgeEnabled: true);

    expect(calls, isEmpty);
  });
}
