import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _boundary = 'lib/core/identity/firebase_identity.dart';

/// Push messaging is outside the boundary and has failures of its own.
const _pushFiles = {
  'lib/main.dart',
  'lib/features/auth/application/auth_controller.dart',
  'lib/features/notifications/application/notification_fcm_controller.dart',
  'lib/features/notifications/application/notification_permission_controller.dart',
};

void main() {
  test('only one file knows the sign-in provider and its error codes', () {
    final boundary = File(_boundary).readAsStringSync();
    final start = boundary.indexOf('const _kinds = {');
    final kinds = boundary.substring(start, boundary.indexOf('};', start));
    final codes = RegExp("'([A-Za-z_-]+)':")
        .allMatches(kinds)
        .map((match) => match.group(1)!)
        .toList();
    expect(codes, hasLength('IdentityFailureKind.'.allMatches(kinds).length));
    expect(codes, contains('wrong-password'));
    final forbidden = RegExp("package:(firebase_auth|google_sign_in)|"
        "['\"](${codes.join('|')})['\"]");
    final failure = RegExp(r'\bFirebase(Auth)?Exception\b');

    final violations = <String>[];
    for (final file in Directory('lib').listSync(recursive: true)) {
      final path = file.path.replaceAll('\\', '/');
      if (file is! File || !path.endsWith('.dart') || path == _boundary) {
        continue;
      }
      final source = file.readAsStringSync();
      for (final match in [
        ...forbidden.allMatches(source),
        if (!_pushFiles.contains(path)) ...failure.allMatches(source),
      ]) {
        violations.add('$path: ${match.group(0)}');
      }
    }
    expect(violations, isEmpty,
        reason: 'ADR-049 keeps the sign-in provider behind Identity');
  });
}
