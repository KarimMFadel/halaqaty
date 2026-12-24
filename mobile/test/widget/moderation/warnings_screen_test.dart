import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/support_contact.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/moderation_routes.dart';

import '../../helpers/fake_moderation_server.dart';
import '../../helpers/small_phone.dart';

final _acknowledge = find.byKey(const Key('acknowledge-w1'));

void main() {
  testWidgets('says why, until when, what a repeat does, and how to object',
      (tester) async {
    await pumpModeration(
        tester,
        FakeModerationServer(warnings: [warningJson('w1', ownedCircles: 2)]),
        myWarningsPath);
    for (final text in [
      'إساءة أو تحرش',
      'كتبت كلامًا مسيئًا في الحلقة',
      'يتوقف احتساب هذا التحذير في 1 مارس 2027.',
      'إذا ارتكبت أي مخالفة أخرى قبل هذا التاريخ فقد يُغلق حسابك.',
      'إذا أُغلق حسابك فستُؤرشف الحلقات النشطة التي تملكها، وعددها الآن: 2.',
      objectionText(rtl: true),
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
  });

  testWidgets('confirming stores it once and keeps the warning readable',
      (tester) async {
    final server = FakeModerationServer(warnings: [warningJson('w1')]);
    await pumpModeration(tester, server, myWarningsPath, rtl: false);
    expect(find.textContaining('you own'), findsNothing);
    await tapInView(tester, _acknowledge);
    expect(server.callsWith('POST').single.path,
        '/users/me/warnings/w1/acknowledgement');
    expect(_acknowledge, findsNothing);
    expect(find.textContaining('You confirmed reading this'), findsOneWidget);
    expect(find.text('Abuse or harassment'), findsOneWidget);
  });

  testWidgets('a failed confirmation can be tried again', (tester) async {
    final server = FakeModerationServer(warnings: [warningJson('w1')]);
    await pumpModeration(tester, server, myWarningsPath);
    server.onCall = (_) => (status: 500, code: 'ERR_INTERNAL');
    await tapInView(tester, _acknowledge);
    expect(find.text('حدث خطأ. حاول مرة أخرى.'), findsOneWidget);
    server.onCall = null;
    await tapInView(tester, _acknowledge);
    expect(_acknowledge, findsNothing);
  });

  testWidgets('a withdrawn warning leaves an empty page', (tester) async {
    await pumpModeration(tester, FakeModerationServer(), myWarningsPath,
        rtl: false);
    expect(find.text('Your account has no warnings'), findsOneWidget);
  });

  test('an address is shown only when there is one', () {
    for (final rtl in [true, false]) {
      expect(objectionText(rtl: rtl, email: ''), isNot(contains('@')));
      expect(objectionText(rtl: rtl, email: 'help@example.test'),
          contains('help@example.test'));
    }
  });

  for (final direction in TextDirection.values) {
    testWidgets('fits 320dp at 200% text (${direction.name})', (tester) async {
      await useSmallPhone(tester);
      await pumpModeration(
          tester,
          FakeModerationServer(warnings: [warningJson('w1', ownedCircles: 2)]),
          myWarningsPath,
          builder: largeText(direction));
      await tapReachable(tester, _acknowledge);
    });
  }
}
