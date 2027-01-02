import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/notifications/application/notification_permission_controller.dart';
import 'package:halaqaty_mobile/main.dart';

import '../helpers/fake_app_server.dart';

void main() {
  const hint = 'Enable notifications to know when sessions start.';

  Future<NotificationPermissionController> showHint(
      WidgetTester tester, List<String> asked) async {
    FlutterSecureStorage.setMockInitialValues({});
    await startApp(tester, FakeAppServer(), overrides: [
      notificationPermissionControllerProvider
          .overrideWith((ref) => NotificationPermissionController(
                loadSettings: () async => _denied,
                requestPermission: () async {
                  asked.add('asked');
                  return _denied;
                },
                secureStorage: const FlutterSecureStorage(),
              )),
    ]);
    asked.clear();
    final controller =
        ProviderScope.containerOf(tester.element(find.byType(MyApp)))
            .read(notificationPermissionControllerProvider.notifier);
    await controller.onFirstSessionEnded();
    await tester.pumpAndSettle();
    return controller;
  }

  testWidgets('the hint leaves by itself and does not come back',
      (tester) async {
    final controller = await showHint(tester, []);
    expect(tester.takeException(), isNull);
    expect(find.text(hint), findsOneWidget);

    await tester.pump(const Duration(seconds: 11));
    await tester.pumpAndSettle();
    expect(find.text(hint), findsNothing);

    await controller.onFirstSessionEnded();
    await tester.pumpAndSettle();
    expect(find.text(hint), findsNothing);
  });

  testWidgets('its button asks for the permission again', (tester) async {
    final asked = <String>[];
    await showHint(tester, asked);
    await tester.tap(find.widgetWithText(SnackBarAction, 'Enable'));
    await tester.pumpAndSettle();
    expect(asked, hasLength(1));
    expect(find.text(hint), findsNothing);
  });
}

const _denied = NotificationSettings(
  authorizationStatus: AuthorizationStatus.denied,
  alert: AppleNotificationSetting.notSupported,
  announcement: AppleNotificationSetting.notSupported,
  badge: AppleNotificationSetting.notSupported,
  carPlay: AppleNotificationSetting.notSupported,
  lockScreen: AppleNotificationSetting.notSupported,
  notificationCenter: AppleNotificationSetting.notSupported,
  showPreviews: AppleShowPreviewSetting.notSupported,
  sound: AppleNotificationSetting.notSupported,
  timeSensitive: AppleNotificationSetting.notSupported,
  criticalAlert: AppleNotificationSetting.notSupported,
  providesAppNotificationSettings: AppleNotificationSetting.notSupported,
);
