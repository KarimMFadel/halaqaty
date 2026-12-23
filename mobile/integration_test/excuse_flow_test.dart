import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/circle_excuses_screen.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/student_excuse_screen.dart';
import 'package:integration_test/integration_test.dart';

import '../test/helpers/fake_excuse_server.dart';

/// T054: one excuse from the student to the teacher and back, over one server.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a refused excuse is explained again and then accepted',
      (tester) async {
    final server = FakeExcuseServer();
    Future<void> tap(String key) async {
      final target = find.byKey(Key(key));
      // A real phone keeps its keyboard open after typing; on a short screen
      // the button then leaves the list before the tap.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    Future<void> write(String reason) async {
      await tester.enterText(find.byKey(const Key('excuseReason')), reason);
      await tester.pump();
      await tap('excuseSend');
    }

    Future<void> openAsStudent() => pumpExcuse(
          tester,
          server,
          StudentExcuseScreen.session(
            occurrence: (
              circleId: 'fajr',
              sessionId: 'session-1',
              scheduleId: null,
              originalLocalDate: null,
            ),
            session: (
              circleName: 'حلقة الفجر',
              startsAt: DateTime.utc(2026, 12, 24, 4),
            ),
          ),
        );

    Future<void> openAsTeacher() => pumpExcuse(
          tester,
          server,
          const CircleExcusesScreen(circleId: 'fajr', circleName: 'حلقة الفجر'),
          userId: 'teacher-1',
        );

    await openAsStudent();
    await write('استيقظت متأخرًا.');
    expect(find.text('قيد المراجعة'), findsOneWidget);

    await openAsTeacher();
    await tap('excuse-new');
    await tap('excuseDecision-rejected');

    await openAsStudent();
    expect(find.text('غير مقبول'), findsWidgets);
    await tap('excuseEdit');
    await write('كنت عند الطبيب.');

    await openAsTeacher();
    await tap('excuse-new');
    expect(find.text('كنت عند الطبيب.'), findsOneWidget);
    await tap('excuseDecision-approved');
    expect(find.text('إذا غاب الطالب، سيُسجَّل غيابه بعذر.'), findsOneWidget);

    await openAsStudent();
    expect(
        find.text('إذا غبت عن الجلسة، سيُسجَّل غيابك بعذر.'), findsOneWidget);
    expect(find.byKey(const Key('excuseEdit')), findsNothing);
  });
}
