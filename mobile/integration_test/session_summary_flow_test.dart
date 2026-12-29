import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/helpers/session_summary_app.dart';
import '../test/widget/progress/progress_test_app.dart';

/// F-011 T023: staff read the summary, make one student's report, and share it.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('staff share a report from the summary of a session',
      (tester) async {
    final app = SessionSummaryApp();
    await app.pump(tester, size: null);
    expect(find.text('سمّعوا: 2 من 5'), findsOneWidget);

    await tapInPage(tester, find.byKey(const Key('sessionReport-layla')));
    await tapInPage(tester, find.byKey(const Key('reportPhrase-effort')));
    expect(visibleText('سورة الملك، الآيات 1 إلى 15'), findsOneWidget);
    await shareReport(tester);
    expect(app.shared, hasLength(1));

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('reportShared-layla')), findsOneWidget);
  });
}
