import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/home_examples.dart';

void main() {
  test('the shared Home examples are up to date', () {
    expect(
      File(homeExamplesFile).readAsStringSync().replaceAll('\r\n', '\n'),
      renderHomeExamples(),
      reason: 'Run: dart run tool/home_examples.dart',
    );
  });
}
