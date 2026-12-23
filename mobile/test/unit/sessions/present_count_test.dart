import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

void main() {
  test('the people present are counted with the Arabic noun forms', () {
    const expected = {
      0: 'لا أحد حاضر',
      1: 'حاضر واحد',
      2: 'حاضران',
      3: '3 حاضرين',
      10: '10 حاضرين',
      11: '11 حاضرًا',
      30: '30 حاضرًا',
      100: '100 حاضر',
      103: '103 حاضرين',
    };
    for (final MapEntry(key: count, value: label) in expected.entries) {
      expect(SessionUiLabels.presentCount(count, true), label);
      expect(SessionUiLabels.livePresent(count, true), 'مباشر · $label');
    }
    expect(SessionUiLabels.livePresent(1, false), 'Live · 1 present');
  });
}
