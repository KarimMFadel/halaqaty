import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/sessions/application/microphone_permission.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('halaqaty/microphone_permission');
  final calls = <String>[];
  Object? response;

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return response;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    for (final access in MicrophoneAccess.values) {
      test('reports ${access.name} from ${platform.name}', () async {
        debugDefaultTargetPlatformOverride = platform;
        response = access.name;

        expect(await const MicrophonePermission().request(), access);
        expect(calls, ['request']);
      });
    }
  }

  test('opens the app settings', () async {
    response = null;

    await const MicrophonePermission().openSettings();

    expect(calls, ['openSettings']);
  });
}
