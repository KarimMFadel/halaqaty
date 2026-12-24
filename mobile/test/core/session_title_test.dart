import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/session_title.dart';

void main() {
  test('a session nobody named reads in the current language', () {
    expect(localizedSessionTitle('Circle Session', rtl: true), 'جلسة الحلقة');
    expect(
        localizedSessionTitle('Circle Session', rtl: false), 'Circle Session');
    expect(localizedSessionTitle('مراجعة', rtl: false), 'مراجعة');
  });

  test('the default of either language is stored as the server default', () {
    for (final text in ['', '  ', 'جلسة الحلقة', 'Circle Session']) {
      expect(storedSessionTitle(text), 'Circle Session');
    }
    expect(storedSessionTitle(' مراجعة '), 'مراجعة');
  });
}
