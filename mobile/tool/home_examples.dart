import 'dart:io';

/// The answers of `GET /users/me/home` that all tests share.
const homeExamplesDirectory = '../docs/contracts/examples/home';

/// Where the app's tests read them, also on a device.
const homeExamplesFile = 'test/helpers/home_examples.dart';

/// Run from `mobile/` after changing an example: `dart run tool/home_examples.dart`.
void main() => File(homeExamplesFile).writeAsStringSync(renderHomeExamples());

/// The Dart file that holds every example under its file name.
String renderHomeExamples() {
  final files = Directory(homeExamplesDirectory)
      .listSync()
      .whereType<File>()
      .where((file) => file.path.endsWith('.json'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  final examples = StringBuffer();
  for (final file in files) {
    final name = file.uri.pathSegments.last.replaceFirst('.json', '');
    final json = file.readAsStringSync().replaceAll('\r\n', '\n');
    examples.write("  '$name': r'''\n$json''',\n");
  }
  return '// Written by tool/home_examples.dart. Do not edit.\n'
      '\n'
      '/// Shared answers of `GET /users/me/home`, by state.\n'
      'const homeExamples = <String, String>{\n'
      '$examples};\n';
}
