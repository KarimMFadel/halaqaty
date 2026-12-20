import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/widget/progress/progress_test_app.dart';

/// T061: the student and the teacher read the same coverage of one Juz.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the student and the teacher see one Juz alike', (tester) async {
    final server = FakeProgressServer()..coveredInDivision = {30: 90};
    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    Future<void> expectLastJuz() async {
      await tap(find.byKey(const Key('progressTab-map')));
      await tap(find.byKey(const Key('mapDivision-juz')));
      await scrollProgressTo(tester, find.byKey(const Key('division-30')));
      expect(visibleText('جزء 30، عم'), findsOneWidget);
      expect(visibleText('90 من 200 آية، 45%'), findsOneWidget);
    }

    await pumpProgress(tester, server);
    await expectLastJuz();

    await pumpProgress(tester, server, location: '/circle');
    await tap(visibleText('أحمد محمد'));
    await expectLastJuz();
  });
}
