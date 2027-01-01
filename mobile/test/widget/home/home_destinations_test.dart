import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/attendance_screen.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/circle_excuses_screen.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/excuse_review_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_discovery_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_join_requests_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/create_circle_screen.dart';
import 'package:halaqaty_mobile/features/progress/presentation/circle_progress_screen.dart';
import 'package:halaqaty_mobile/features/progress/presentation/recitation_detail_screen.dart';
import 'package:halaqaty_mobile/features/progress/presentation/student_frame.dart';
import 'package:halaqaty_mobile/features/progress/presentation/student_progress_screen.dart';
import 'package:halaqaty_mobile/features/progress/presentation/surah_detail_screen.dart';
import 'package:halaqaty_mobile/features/scheduling/presentation/calendar_screen.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_screen.dart';

import '../../helpers/fake_session_media.dart';
import '../../helpers/fake_session_room.dart';
import '../../helpers/home_test_app.dart';

// Each card opens the page of the very thing it names, not only the right kind
// of page.

/// An identifier of the shared examples.
String _id(String end) => '24000000-0000-4000-8000-0000000000$end';

/// The page that [key] opens, through the entry [menuEntry] of its menu.
Future<T> _open<T extends Widget>(WidgetTester tester, String key,
    {int? menuEntry}) async {
  await tapHome(tester, key);
  if (menuEntry != null) {
    await tester.tap(find.byType(MenuItemButton).at(menuEntry));
    await tester.pumpAndSettle();
  }
  return tester.widget<T>(find.byType(T));
}

(String, String, String, String) _facts(StaffStudent student) =>
    (student.id, student.name, student.circleId, student.circleName);

int _circlesTab(WidgetTester tester) =>
    DefaultTabController.of(tester.element(find.byType(TabBar))).index;

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  for (final (example, session, circle, name, isStaff) in [
    ('student-live', '46', '01', 'حلقة الفجر', false),
    ('staff-live', '47', '02', 'حلقة النور', true),
  ]) {
    testWidgets('$example joins its own room, with the rights of its role',
        (tester) async {
      await showHome(tester, example,
          app: (server) => HomeTestApp(server, overrides: [
                sessionRoomControllerProvider(_id(session)).overrideWith((_) =>
                    fakeRoomController(
                        api: FakeRoomApi(),
                        media: FakeMicrophoneMedia(),
                        permission: FakeMicrophonePermission(),
                        realtime: FakeRoomRealtime())),
              ]));
      final room = await _open<SessionRoomScreen>(tester, 'homeJoin');
      expect(room.sessionId, _id(session));
      expect(room.circleId, _id(circle));
      expect(room.circleName, name);
      expect(room.canCorrectAttendance, isStaff);
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final (entry, id, name) in [(0, '29', 'ليان'), (1, '28', 'يوسف')]) {
    testWidgets('setting an assignment opens student $name of the circle',
        (tester) async {
      await showHome(tester, 'staff-normal');
      final page = await _open<StudentProgressScreen>(
          tester, 'homeSetAssignments',
          menuEntry: entry);
      expect(_facts(page.student), (_id(id), name, _id('02'), 'حلقة النور'));
    });
  }

  for (final (entry, id, name, circle, circleName) in [
    (0, '28', 'يوسف', '02', 'حلقة النور'),
    (2, '29', 'ليان', '03', 'حلقة الهدى'),
  ]) {
    testWidgets('who needs you opens $name in their own circle',
        (tester) async {
      await showHome(tester, 'staff-normal', change: (answer) {
        final students =
            (answer['circles'] as HomeJson)['needs_you'] as List<dynamic>;
        (students.last as HomeJson)
          ..['circle_id'] = _id('03')
          ..['circle_name'] = 'حلقة الهدى';
      });
      final page = await _open<StudentProgressScreen>(tester, 'homeNeedsYou',
          menuEntry: entry);
      expect(_facts(page.student), (_id(id), name, _id(circle), circleName));
    });
  }

  for (final (entry, id, name, circle, circleName, surah) in [
    (0, '2c', 'أنس', '02', 'حلقة النور', 87),
    (1, '2d', 'هدى', '03', 'حلقة الهدى', 96),
  ]) {
    testWidgets('an assessment opens Surah $surah of $name', (tester) async {
      await showHome(tester, 'staff-normal');
      final page = await _open<SurahDetailScreen>(tester, 'homeAssessments',
          menuEntry: entry);
      expect(page.surahId, surah);
      expect(_facts(page.student!), (_id(id), name, _id(circle), circleName));
    });
  }

  testWidgets('requests and excuses open their own circle or request',
      (tester) async {
    await showHome(tester, 'staff-normal');
    final requests =
        await _open<CircleJoinRequestsScreen>(tester, 'homeJoinRequests');
    expect(requests.circleId, _id('02'));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    final excuse = await _open<ExcuseReviewScreen>(tester, 'homeExcuses');
    expect(excuse.requestId, _id('3c'));
    await tester.pumpWidget(const SizedBox());

    await showHome(tester, 'staff-normal', change: (answer) {
      final excuses =
          homePart(answer, 'circles', 'waiting')['excuses'] as List<dynamic>;
      (excuses.single as HomeJson)
        ..remove('request_id')
        ..['count'] = 3;
    });
    final list = await _open<CircleExcusesScreen>(tester, 'homeExcuses');
    expect((list.circleId, list.circleName), (_id('02'), 'حلقة النور'));
  });

  testWidgets('the last sessions open the newest one', (tester) async {
    await showHome(tester, 'staff-normal');
    final page = await _open<AttendanceScreen>(tester, 'homeLastSessions');
    expect(page.sessionId, _id('37'));
    expect((page.circleId, page.circleName), (_id('02'), 'حلقة النور'));
    expect(page.canCorrect, isTrue);
  });

  testWidgets('good news opens the circle of the chosen student',
      (tester) async {
    await showHome(tester, 'staff-quiet');
    final page =
        await _open<CircleProgressScreen>(tester, 'homeGoodNews', menuEntry: 2);
    expect(page.circleId, _id('03'));
  });

  for (final (example, key, recitation) in [
    ('student-normal', 'homeImprovement', '14'),
    ('student-weak-grade', 'homeWeakGrade', '15'),
    ('student-weak-grade', 'homeProof', '16'),
  ]) {
    testWidgets('$key opens its recitation', (tester) async {
      await showHome(tester, example);
      final page = await _open<RecitationDetailScreen>(tester, key);
      expect(page.recitationId, _id(recitation));
    });
  }

  testWidgets('the milestone opens its Surah', (tester) async {
    await showHome(tester, 'student-normal');
    final page = await _open<SurahDetailScreen>(tester, 'homeMilestone');
    expect((page.surahId, page.student), (70, null));
  });

  testWidgets('the calendar button opens Calendar', (tester) async {
    await showHome(tester, 'student-normal');
    await tester.tap(find.byTooltip('التقويم'));
    await tester.pumpAndSettle();
    expect(find.byType(CalendarScreen), findsOneWidget);
  });

  testWidgets('Discover and My circles open their list each time',
      (tester) async {
    await showHome(tester, 'new-account',
        change: (answer) => (answer['start'] as HomeJson)['join_requests'] = 1);
    for (final (key, tab) in [
      ('homeOwnJoinRequests', 0),
      ('homeOwnJoinRequests', 0),
      ('homeDiscover', 1),
      ('homeDiscover', 1),
      ('homeOwnJoinRequests', 0),
    ]) {
      await tapHome(tester, key);
      expect(_circlesTab(tester), tab, reason: key);
      // The person goes to the other list before returning.
      await tester.tap(find.byType(Tab).at(1 - tab));
      await tester.pumpAndSettle();
      expect(_circlesTab(tester), 1 - tab);

      // The bar returns to what was open, and does not choose a list.
      await tester.tap(find.text('الرئيسية'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('الحلقات'));
      await tester.pumpAndSettle();
      expect(_circlesTab(tester), 1 - tab);
      await tester.tap(find.text('الرئيسية'));
      await tester.pumpAndSettle();
    }
  });

  for (final (key, tab) in [('homeDiscover', 1), ('homeOwnJoinRequests', 0)]) {
    testWidgets('$key closes the pages that are open over the lists',
        (tester) async {
      await showHome(tester, 'new-account',
          change: (answer) =>
              (answer['start'] as HomeJson)['join_requests'] = 1);
      await tapHome(tester, key);
      for (var depth = 0; depth < 2; depth++) {
        unawaited(circlesNavigatorKey.currentState!.push(
            MaterialPageRoute<void>(
                builder: (_) => const CreateCircleScreen())));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('الرئيسية'));
      await tester.pumpAndSettle();

      await tapHome(tester, key);
      expect(find.byType(CreateCircleScreen), findsNothing);
      expect(_circlesTab(tester), tab);
    });
  }

  testWidgets('a page that asks before it is left stays with its words',
      (tester) async {
    await showHome(tester, 'new-account');
    await tapHome(tester, 'homeDiscover');
    unawaited(circlesNavigatorKey.currentState!.push(MaterialPageRoute<void>(
        builder: (_) => const PopScope(
            canPop: false, child: Material(child: Text('Unshared words'))))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الرئيسية'));
    await tester.pumpAndSettle();

    await tapHome(tester, 'homeDiscover');
    expect(find.text('Unshared words'), findsOneWidget);
  });
}
