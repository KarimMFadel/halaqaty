import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/moderation/domain/moderation_models.dart';
import 'package:halaqaty_mobile/features/profile/data/profile_api_client.dart';

import '../../helpers/fake_moderation_server.dart';

void main() {
  test('is_staff is false when the server does not send it', () {
    ProfileUser parse(Map<String, dynamic> more) => ProfileUser.fromJson({
          'id': 'u',
          'firebase_uid': 'f',
          'created_at': '2026-12-24T00:00:00Z',
          ...more,
        });
    expect(parse({}).isStaff, isFalse);
    expect(parse({'is_staff': true}).isStaff, isTrue);
  });

  test('closing needs a serious reason or a repeat, and a person to close', () {
    StaffReport report({bool canWarn = true, bool canCloseForRepeat = false}) =>
        StaffReport.fromJson(reportJson('r1',
            canWarn: canWarn, canCloseForRepeat: canCloseForRepeat));
    expect([
      for (final reason in ModerationReason.values)
        if (report().canCloseFor(reason)) reason.wire,
    ], [
      'sexual_content',
      'threats',
      'child_safety'
    ]);
    expect(report().canCloseFor(null), isFalse);
    expect(report(canCloseForRepeat: true).canCloseFor(ModerationReason.spam),
        isTrue);
    expect(
        report(canWarn: false).canCloseFor(ModerationReason.threats), isFalse);
  });

  test('length is counted in code points after trimming', () {
    expect(isWithinLength('  ${'ا' * 9} ', 10, 500), isFalse);
    expect(isWithinLength('ا' * 10, 10, 500), isTrue);
    expect(isWithinLength('😀' * 500, 10, 500), isTrue);
    expect(isWithinLength('ا' * 501, 10, 500), isFalse);
  });
}
