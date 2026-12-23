import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/phone_time_zone.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';
import 'package:halaqaty_mobile/features/scheduling/application/calendar_controller.dart';

import '../../helpers/stub_auth_notifier.dart';

ProviderContainer _container({required String stored, String? phone}) {
  final container = ProviderContainer(overrides: [
    authControllerProvider.overrideWith((_) => StubAuthNotifier(
            initialState: AuthState(
          status: AuthStatus.authenticated,
          user: BackendUser(
            id: 'user',
            displayName: 'User',
            preferredLanguage: 'ar',
            firebaseUid: 'firebase-user',
            createdAt: DateTime.utc(2026),
            timezone: stored,
          ),
        ))),
    phoneTimeZoneProvider.overrideWith((_) async => phone),
  ]);
  addTearDown(container.dispose);
  return container;
}

void main() {
  for (final (name, stored, phone, shown) in [
    ('the chosen zone wins', 'Asia/Riyadh', 'Africa/Cairo', 'Asia/Riyadh'),
    ('no chosen zone uses the phone', 'UTC', 'Africa/Cairo', 'Africa/Cairo'),
    ('an unknown phone zone is not used', 'UTC', 'Mars/Base', 'UTC'),
    ('a silent phone keeps UTC', 'UTC', null, 'UTC'),
  ]) {
    test(name, () async {
      final container = _container(stored: stored, phone: phone);
      container.read(viewerTimeZoneProvider);
      await container.read(phoneTimeZoneProvider.future);
      expect(container.read(viewerTimeZoneProvider), shown);
    });
  }

  test('an open calendar follows the phone zone without starting over',
      () async {
    final container = _container(stored: 'UTC', phone: 'Africa/Cairo');
    container.listen(calendarControllerProvider, (_, __) {});
    final calendar = container.read(calendarControllerProvider.notifier);
    expect(calendar.timezone, 'UTC');

    await container.read(phoneTimeZoneProvider.future);
    await container.pump();

    expect(calendar.timezone, 'Africa/Cairo');
    expect(container.read(calendarControllerProvider.notifier), same(calendar));
  });
}
