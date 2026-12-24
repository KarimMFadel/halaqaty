import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/app/app_locale_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  AppLocaleController start(String phoneLanguage) {
    final controller = AppLocaleController(
      readPlatformLocale: () => Locale(phoneLanguage),
      storage: const FlutterSecureStorage(),
    );
    addTearDown(controller.dispose);
    return controller;
  }

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('the next start uses the profile language, not the phone language',
      () async {
    start('en').applyProfileLanguage('ar');
    await pumpEventQueue();

    final next = start('en');
    await pumpEventQueue();
    expect(next.state, const Locale('ar'));
  });

  test('logout forgets the profile language', () async {
    final controller = start('ar')..applyProfileLanguage('en');
    await pumpEventQueue();
    controller.restorePlatformFallback();
    await pumpEventQueue();
    expect(controller.state, const Locale('ar'));

    final next = start('ar');
    await pumpEventQueue();
    expect(next.state, const Locale('ar'));
  });

  test('a language applied before the stored one is read stays', () async {
    start('ar').applyProfileLanguage('ar');
    await pumpEventQueue();

    final controller = start('ar')..applyProfileLanguage('en');
    await pumpEventQueue();
    expect(controller.state, const Locale('en'));
  });
}
