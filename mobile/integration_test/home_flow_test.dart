import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_discovery_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_join_requests_screen.dart';
import 'package:halaqaty_mobile/features/home/presentation/home_screen.dart';
import 'package:halaqaty_mobile/features/progress/presentation/my_progress_screen.dart';
import 'package:integration_test/integration_test.dart';

import '../test/helpers/home_server.dart';
import '../test/helpers/home_test_app.dart';

Finder _key(String key) => find.byKey(Key(key));

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
  expect(find.byType(HomeScreen), findsOneWidget);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  testWidgets('a student reads what is next and opens it', (tester) async {
    await HomeTestApp(HomeServer(homeExample('student-normal'))).pump(tester);
    expect(_key('homeCountdown'), findsOneWidget);

    await _tap(tester, _key('homeOpenAssignment'));
    expect(find.byType(MyProgressScreen), findsOneWidget);
    await _back(tester);

    await _tap(tester, _key('homeJourney'));
    expect(find.byType(MyProgressScreen), findsOneWidget);
    await _back(tester);
  });

  testWidgets('a teacher answers what waits, and Home is up to date',
      (tester) async {
    final server = HomeServer(homeExample('staff-normal'));
    await HomeTestApp(server).pump(tester);

    await _tap(tester, _key('homeJoinRequests'));
    expect(find.byType(CircleJoinRequestsScreen), findsOneWidget);
    server.answer = homeExample('staff-quiet');
    await _back(tester);
    expect(_key('homeNothingWaiting'), findsOneWidget);
  });

  testWidgets('a new account finds a circle', (tester) async {
    await HomeTestApp(HomeServer(homeExample('new-account'))).pump(tester);
    expect(_key('homeInviteLink'), findsOneWidget);
    expect(_key('homeCreateCircle'), findsOneWidget);

    await _tap(tester, _key('homeDiscover'));
    expect(find.byType(CircleDiscoveryScreen), findsOneWidget);
    expect(_key('circleDiscoverySearchField'), findsOneWidget);
  });
}
