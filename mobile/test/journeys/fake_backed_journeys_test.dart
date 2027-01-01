import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../../integration_test/fake_backed_journeys.dart';

/// Files that need a real backend or a device, so this suite cannot run them.
const _deviceOnlyFiles = {
  'account_deletion_live_test.dart',
  'account_deletion_visual_test.dart',
  'attendance_flow_test.dart',
  'chat_direct_flow_test.dart',
  'chat_media_flow_test.dart',
  'home_visual_test.dart',
  'livekit_media_session_test.dart',
  'queue_grading_history_test.dart',
  'queue_late_join_opt_out_test.dart',
  'schedule_calendar_flow_test.dart',
  'schedule_management_flow_test.dart',
  'schedule_overlap_flow_test.dart',
  'teacher_round_journey_test.dart',
  'ux_visual_journey_test.dart',
  'wave0_shell_visual_test.dart',
  'wave1_circles_visual_test.dart',
  'wave2_sessions_visual_test.dart',
};

/// The host has no native plugins; stand in for the two the journeys touch.
void _mockNativePlugins() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    const MethodChannel('com.llfbandit.record/messages'),
    (_) async => null,
  );
  Object? clipboard;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData') clipboard = call.arguments;
    return call.method == 'Clipboard.getData' ? clipboard : null;
  });
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUp(_mockNativePlugins);

  test('every integration file is bundled or listed as device-only', () {
    final files = Directory('integration_test')
        .listSync()
        .map((entry) => entry.uri.pathSegments.last)
        .where((name) => name.endsWith('_test.dart'))
        .toSet();

    expect({...fakeBackedJourneys.keys, ..._deviceOnlyFiles}, files);
  });

  test('every integration file shows the app theme, never a bare app', () {
    final journeys = Directory('integration_test')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'));
    // Journeys may also borrow their app from a shared test file.
    final borrowed = {
      for (final journey in journeys)
        for (final import in RegExp(r"import '\.\./(test/[^']+)'")
            .allMatches(journey.readAsStringSync()))
          import.group(1)!,
    }..remove('test/helpers/halaqaty_test_app.dart');
    expect(borrowed, isNotEmpty);

    final bareApps = [...journeys, ...borrowed.map(File.new)]
        .where((file) => RegExp(r'\b(Material|Widgets|Cupertino)App\b')
            .hasMatch(file.readAsStringSync()))
        .map((file) => file.uri.pathSegments.last);

    expect(bareApps, isEmpty, reason: 'Use HalaqatyTestApp instead.');
  });

  fakeBackedJourneys.forEach(group);
}
