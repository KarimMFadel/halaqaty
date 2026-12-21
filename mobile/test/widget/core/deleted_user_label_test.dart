import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/deleted_user.dart';

import '../../helpers/halaqaty_test_app.dart';

void main() {
  test('a missing name becomes the deleted-user label in each language', () {
    expect(nameOrDeletedUser(null, rtl: true), 'مستخدم محذوف');
    expect(nameOrDeletedUser(null, rtl: false), 'Deleted user');
    expect(nameOrDeletedUser('Amina', rtl: true), 'Amina');
  });

  for (final rtl in [true, false]) {
    testWidgets('label is muted, read once and fits 200% text (rtl: $rtl)',
        (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(HalaqatyTestApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Directionality(
            textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
            child: const Scaffold(
              body: SizedBox(width: 160, child: DeletedUserLabel()),
            ),
          ),
        ),
      ));

      final label = rtl ? 'مستخدم محذوف' : 'Deleted user';
      expect(find.bySemanticsLabel(label), findsOneWidget);
      final context = tester.element(find.byType(DeletedUserLabel));
      expect(tester.widget<Text>(find.text(label)).style?.color,
          Theme.of(context).colorScheme.onSurfaceVariant);
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });
  }
}
