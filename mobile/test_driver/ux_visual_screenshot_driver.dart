import 'dart:io';

import 'package:integration_test/integration_test_driver_extended.dart';

Future<void> main() async {
  final output = Directory('../artifacts').createTempSync('android-ux-');
  stdout.writeln('Android UX captures: ${output.path}');
  await integrationDriver(
    onScreenshot: (String name, List<int> bytes,
        [Map<String, Object?>? args]) async {
      final file =
          await File('${output.path}/$name.png').create(recursive: true);
      await file.writeAsBytes(bytes);
      return true;
    },
  );
}
