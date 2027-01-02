import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';
import 'package:halaqaty_mobile/features/home/application/home_side.dart';

import '../../helpers/stub_auth_notifier.dart';

/// Storage that never answers.
class _SilentStorage extends Fake implements FlutterSecureStorage {
  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) =>
      Completer<String?>().future;
}

ProviderContainer _signedIn(String userId) {
  final container = ProviderContainer(overrides: [
    authControllerProvider.overrideWith((_) => StubAuthNotifier(
          initialState: AuthState(
            status: AuthStatus.authenticated,
            sessionId: 'session-$userId',
            user: BackendUser(
              id: userId,
              firebaseUid: 'firebase-$userId',
              displayName: 'Ali',
              preferredLanguage: 'ar',
              createdAt: DateTime.utc(2026),
            ),
          ),
        )),
  ]);
  addTearDown(container.dispose);
  return container;
}

Future<HomeSide?> _restored(ProviderContainer container) async {
  container.read(homeSideProvider);
  await pumpEventQueue();
  return container.read(homeSideProvider);
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('each account on a phone keeps its own side', () async {
    _signedIn('teacher')
        .read(homeSideProvider.notifier)
        .choose(HomeSide.learning);
    await pumpEventQueue();

    expect(await _restored(_signedIn('teacher')), HomeSide.learning);
    expect(await _restored(_signedIn('other')), HomeSide.circles);
  });

  test('a choice made before the remembered side is read stays', () async {
    FlutterSecureStorage.setMockInitialValues(
        {'halaqaty_home_side_teacher': 'circles'});
    final container = _signedIn('teacher');
    container.read(homeSideProvider.notifier).choose(HomeSide.learning);
    await pumpEventQueue();
    expect(container.read(homeSideProvider), HomeSide.learning);
  });

  test('it is unknown until the remembered side is read', () async {
    final container = _signedIn('teacher');
    expect(container.read(homeSideProvider), isNull);
    await pumpEventQueue();
    expect(container.read(homeSideProvider), HomeSide.circles);
  });

  test('an unknown remembered side is ignored', () async {
    FlutterSecureStorage.setMockInitialValues(
        {'halaqaty_home_side_teacher': 'other'});
    expect(await _restored(_signedIn('teacher')), HomeSide.circles);
  });

  // A widget test fails when a timer is left running.
  testWidgets('leaving before the remembered side is read ends the wait',
      (tester) async {
    HomeSideController(_SilentStorage(), userId: 'teacher').dispose();
  });
}
