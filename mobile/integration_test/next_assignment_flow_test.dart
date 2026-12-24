import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/widget/progress/progress_test_app.dart';

/// F-021 T017: staff set what the student prepares, and the student sees it.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('staff set an assignment and the student sees it',
      (tester) async {
    final server = FakeProgressServer();
    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await pumpProgress(tester, server, location: '/circle');
    await tap(visibleText('أحمد محمد'));
    await tap(find.byKey(const Key('assignmentOpen-nearRevision')));
    await tap(find.byKey(const Key('rangeToAyah')));
    await tap(find.text('5').last);
    await tap(find.byKey(const Key('assignmentUseRange')));
    await tap(find.byKey(const Key('assignmentSave')));
    expect(find.text('حُفظ الواجب'), findsOneWidget);

    server.myAssignments = [
      {
        'circle_id': 'fajr',
        'circle_name': 'حلقة الفجر',
        'parts': server.assignments['ahmad'],
      },
    ];
    await pumpProgress(tester, server);
    expect(find.text('واجبك القادم'), findsOneWidget);
    expect(visibleText('مراجعة قريبة'), findsOneWidget);
    expect(visibleText('الفاتحة 1–5'), findsOneWidget);
    expect(visibleText('حفظ جديد'), findsNothing);
  });
}
