import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/attendance_screen.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/circle_excuses_screen.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/excuse_review_screen.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_discovery_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_invitation_inbox_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_join_requests_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_join_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/create_circle_screen.dart';
import 'package:halaqaty_mobile/features/home/presentation/session_block.dart';
import 'package:halaqaty_mobile/features/progress/presentation/circle_progress_screen.dart';
import 'package:halaqaty_mobile/features/progress/presentation/my_progress_screen.dart';
import 'package:halaqaty_mobile/features/progress/presentation/quran_map.dart';
import 'package:halaqaty_mobile/features/progress/presentation/recitation_detail_screen.dart';
import 'package:halaqaty_mobile/features/progress/presentation/student_progress_screen.dart';
import 'package:halaqaty_mobile/features/progress/presentation/surah_detail_screen.dart';
import 'package:halaqaty_mobile/features/scheduling/presentation/calendar_screen.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_presence.dart';

import '../../helpers/home_examples.dart';
import '../../helpers/home_server.dart';
import '../../helpers/home_test_app.dart';
import '../../helpers/small_phone.dart';

String _countdown(WidgetTester tester) => tester
    .widget<Text>(homeKey('homeCountdown'))
    .textSpan!
    .toPlainText()
    .replaceAll(RegExp(' +'), ' ');

Iterable<SessionButton> _goldButtons(WidgetTester tester) => tester
    .widgetList<SessionButton>(find.byType(SessionButton))
    .where((button) => button.isGold);

/// Storage whose read takes as long as [value].
class _SlowStorage extends Fake implements FlutterSecureStorage {
  _SlowStorage(this.value);

  final Future<String?> value;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      invocation.memberName == #read ? value : super.noSuchMethod(invocation);
}

/// How far Home scrolls.
double _scrolling(WidgetTester tester) => tester
    .state<ScrollableState>(find
        .descendant(of: homeKey('homeList'), matching: find.byType(Scrollable))
        .first)
    .position
    .maxScrollExtent;

/// The session of [side] should have started, and did not.
void _makeDue(HomeJson answer, String side) => homePart(answer, side, 'session')
  ..['state'] = 'due'
  ..['starts_at'] = '2027-01-07T15:50:00Z'
  ..['ends_at'] = '2027-01-07T16:50:00Z';

/// A circle of [count] students, five of them without an assignment.
void _setStudents(HomeJson answer, int count) {
  final readiness = homePart(answer, 'circles', 'readiness');
  readiness
    ..['student_count'] = count
    ..['without_assignment'] = [
      for (final name in ['ليان', 'يوسف', 'عبد الرحمن', 'مريم', 'هدى'])
        {'student_id': 'student-$name', 'display_name': name},
    ];
}

/// States that no example has, each with more to show than its example.
final _tallStates = <(String, String, void Function(HomeJson))>[
  ('staff when it is time', 'staff-normal', (it) => _makeDue(it, 'circles')),
  (
    'both roles when it is time to teach',
    'both-normal',
    (it) => _makeDue(it, 'circles')
  ),
  (
    'staff with 26 students',
    'staff-normal',
    (it) => _setStudents(it, 26),
  ),
  (
    'staff with 26 students when it is time',
    'staff-normal',
    (it) {
      _setStudents(it, 26);
      _makeDue(it, 'circles');
    }
  ),
  (
    'both roles with 26 students',
    'both-normal',
    (it) => _setStudents(it, 26),
  ),
  (
    'a student with a pending excuse',
    'student-normal',
    (it) => homePart(it, 'learning', 'session')['excuse_status'] = 'pending'
  ),
];

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  group('session block', () {
    testWidgets('says how long is left, where, when, and what to prepare',
        (tester) async {
      await showHome(tester, 'student-normal');
      expect(_countdown(tester), 'بعد 23 ساعة');
      final words = homeWords(tester, 'homeSession');
      expect(words, contains('حلقة الفجر، غدًا 5:00\u00A0م'));
      expect(words, contains('الملك 23–30 حفظ جديد'));
      expect(words, contains('والقلم 1–33 مراجعة قريبة'));
      expect(words, contains('بها تكتمل تلاوتك لسورة الملك'));

      await tapHome(tester, 'homeOpenAssignment');
      expect(find.byType(MyProgressScreen), findsOneWidget);
    });

    testWidgets('counts down by itself, from hours to minutes to the start',
        (tester) async {
      final server = await showHome(tester, 'student-normal', app: englishHome);
      expect(_countdown(tester), 'In 23 hours');
      // Without another answer, Home has only its own clock.
      server.answer = null;
      await tester.pump(const Duration(minutes: 1));
      expect(_countdown(tester), 'In 22 hours');
      await tester.pump(const Duration(hours: 22));
      expect(_countdown(tester), 'In 59 minutes');
      await tester.pump(const Duration(minutes: 58, seconds: 1));
      expect(_countdown(tester), 'In less than a minute');
      await tester.pump(const Duration(minutes: 1));
      expect(_countdown(tester), 'It is time The session has not started yet');
      expect(homeWords(tester, 'homeSession'), contains('today 5:00\u00A0PM'));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('one and two are words in Arabic, and days start at 48 hours',
        (tester) async {
      for (final (startsAt, words) in [
        ('2027-01-09T16:00:00Z', 'بعد يومين'),
        ('2027-01-09T15:59:00Z', 'بعد 47 ساعة'),
        ('2027-01-07T17:00:00Z', 'بعد ساعة'),
        ('2027-01-07T16:02:00Z', 'بعد دقيقتين'),
        ('2027-01-07T16:00:59Z', 'بعد أقل من دقيقة'),
      ]) {
        await showHome(tester, 'student-normal',
            change: (answer) =>
                homePart(answer, 'learning', 'session')['starts_at'] =
                    startsAt);
        expect(_countdown(tester), words);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('is not announced again when the countdown changes',
        (tester) async {
      final semantics = tester.ensureSemantics();
      await showHome(tester, 'student-normal', app: englishHome);
      expect(
          tester
              .getSemantics(homeKey('homeCountdown'))
              .flagsCollection
              .isLiveRegion,
          isFalse);
      semantics.dispose();
    });

    testWidgets('a session far away names its date', (tester) async {
      await showHome(tester, 'student-normal',
          app: englishHome,
          change: (answer) =>
              homePart(answer, 'learning', 'session')['starts_at'] =
                  '2027-02-02T15:00:00Z');
      expect(homeWords(tester, 'homeSession'),
          contains('Tuesday, February 2, 5:00\u00A0PM'));
    });

    for (final (example, isStaff) in [
      ('student-normal', false),
      ('staff-normal', true)
    ]) {
      testWidgets('once it is time, $example has the right button',
          (tester) async {
        await showHome(tester, example, change: (answer) {
          homePart(answer, isStaff ? 'circles' : 'learning', 'session')
            ..['state'] = 'due'
            ..['starts_at'] = '2027-01-07T15:50:00Z'
            ..['ends_at'] = '2027-01-07T16:50:00Z';
        });
        expect(_countdown(tester), 'حان الموعد ولم تبدأ الجلسة بعد');
        expect(homeKey('homeOpenAssignment'), findsNothing);
        expect(homeKey('homeOpenCalendar'),
            isStaff ? findsOneWidget : findsNothing);
        expect(_goldButtons(tester), hasLength(isStaff ? 1 : 0));
        if (isStaff) {
          expect(homeWords(tester, 'homeSession'),
              contains('8 من 10 طلاب لهم واجب\nالباقي: ليان ويوسف'));
          expect(homeKey('homeSetAssignments'), findsNothing);
          await tapHome(tester, 'homeOpenCalendar');
          expect(find.byType(CalendarScreen), findsOneWidget);
        }
        await tester.pumpWidget(const SizedBox());
      });
    }

    for (final example in ['student-live', 'staff-live']) {
      testWidgets('$example offers only to join, unless in another room',
          (tester) async {
        await showHome(tester, example,
            app: (server) => HomeTestApp(server, overrides: [
                  isInLiveRoomProvider.overrideWithValue(() => true),
                ]));
        expect(_countdown(tester), 'الآن الجلسة مباشرة');
        expect(tester.widgetList(find.byType(SessionButton)), hasLength(1));

        await tapHome(tester, 'homeJoin');
        expect(homeKey('homeAlreadyInRoom'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      });
    }

    testWidgets('without a planned session the assignment names its circle',
        (tester) async {
      await showHome(tester, 'student-normal',
          change: (answer) =>
              (answer['learning'] as HomeJson).remove('session'));
      expect(_countdown(tester), 'لا جلسة مقررة');
      expect(homeWords(tester, 'homeSession'), contains('حلقة الفجر'));
      expect(homeKey('homeOpenAssignment'), findsOneWidget);
    });

    testWidgets('without an assignment it says where one will appear',
        (tester) async {
      await showHome(tester, 'student-quiet');
      expect(homeWords(tester, 'homeSession'),
          contains('لم يُحدّد واجب بعد\nيظهر هنا عندما يحدده معلمك'));
      expect(find.byType(SessionButton), findsNothing);
    });

    testWidgets('a part that was begun shows what is left', (tester) async {
      await showHome(tester, 'student-normal', app: englishHome,
          change: (answer) {
        final parts = homePart(answer, 'learning', 'assignment')['parts']
            as List<dynamic>;
        (parts.first as HomeJson)['rest'] = {
          'surah_id': 67,
          'from_ayah': 27,
          'to_ayah': 30,
        };
      });
      expect(homeWords(tester, 'homeSession'),
          contains('Al-Mulk 27–30 left, new'));
    });

    for (final (example, side, action) in [
      ('student-normal', 'learning', 'homeOpenAssignment'),
      ('staff-normal', 'circles', 'homeSetAssignments'),
    ]) {
      testWidgets('of an unknown kind says nothing, but $example can prepare',
          (tester) async {
        await showHome(tester, example,
            change: (answer) => homePart(answer, side, 'session')
              ..['state'] = 'postponed'
              ..['excuse_status'] = 'pending'
              ..['starts_at'] = '2027-01-07T15:00:00Z');
        expect(homeKey('homeCountdown'), findsNothing);
        expect(homeKey('homeJoin'), findsNothing);
        expect(homeKey('homeOpenCalendar'), findsNothing);
        final words = homeWords(tester, 'homeSession');
        expect(words, isNot(contains('عذرك')));
        expect(words, isNot(contains('اليوم')));
        expect(homeKey(action), findsOneWidget);
        if (side == 'learning') expect(words, contains('حلقة الفجر'));
      });
    }

    testWidgets('does not count under another page', (tester) async {
      await showHome(tester, 'student-normal', app: englishHome);
      String countdown() => tester
          .widget<Text>(
              find.byKey(const Key('homeCountdown'), skipOffstage: false))
          .textSpan!
          .toPlainText();

      await tapHome(tester, 'homeOpenAssignment');
      final before = countdown();
      await tester.pump(const Duration(hours: 2));
      await tester.pump();
      expect(countdown(), before);
    });

    testWidgets('while live, staff join and do not set assignments',
        (tester) async {
      await showHome(tester, 'staff-live',
          change: (answer) => (answer['circles'] as HomeJson)['readiness'] =
              homePart(homeExample('staff-normal'), 'circles', 'readiness'));
      expect(homeKey('homeJoin'), findsOneWidget);
      expect(homeKey('homeSetAssignments'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('students with the same first name are told apart',
        (tester) async {
      await useSmallPhone(tester);
      useHomePhone(tester, const Size(320, 640));
      const names = [
        'يوسف عبد الرحمن محمود السيد إبراهيم المنياوي',
        'يوسف عبد الرحمن محمود السيد إبراهيم الشرقاوي',
      ];
      await showHome(tester, 'staff-normal', change: (answer) {
        final students =
            homePart(answer, 'circles', 'readiness')['without_assignment']
                as List<dynamic>;
        for (final (index, name) in names.indexed) {
          (students[index] as HomeJson)['display_name'] = name;
        }
      });
      await tapHome(tester, 'homeSetAssignments');
      for (final name in names) {
        final label = find.descendant(
            of: find.byType(MenuItemButton),
            matching: find.textContaining(name));
        final paragraph = tester.renderObject<RenderParagraph>(
            find.descendant(of: label, matching: find.byType(RichText)));
        expect(paragraph.didExceedMaxLines, isFalse);
        expect(paragraph.size.height, greaterThan(30), reason: 'it wraps');
        expect(tester.getRect(label).left, greaterThanOrEqualTo(0));
        expect(tester.getRect(label).right, lessThanOrEqualTo(320));
        expect(homeWords(tester, 'homeSession'), contains(name));
      }
    });

    for (final (status, words, isGold) in [
      ('pending', 'عذرك بانتظار الرد', true),
      ('approved', 'قُبل عذرك عن هذه الجلسة', false),
    ]) {
      testWidgets('an excuse that is $status shows', (tester) async {
        await showHome(tester, 'student-normal',
            change: (answer) =>
                homePart(answer, 'learning', 'session')['excuse_status'] =
                    status);
        expect(homeWords(tester, 'homeSession'), contains(words));
        expect(_goldButtons(tester), hasLength(isGold ? 1 : 0));
        expect(homeKey('homeOpenAssignment'), findsOneWidget);
      });
    }

    testWidgets('staff see who is left, and open one from a small menu',
        (tester) async {
      await showHome(tester, 'staff-normal');
      expect(homeWords(tester, 'homeSession'),
          contains('8 من 10 طلاب لهم واجب\nالباقي: ليان ويوسف'));
      await tapHome(tester, 'homeSetAssignments');
      expect(find.byType(MenuItemButton), findsNWidgets(2));
      expect(find.byType(Dialog), findsNothing);

      await tester.tapAt(const Offset(5, 300));
      await tester.pumpAndSettle();
      expect(find.byType(MenuItemButton), findsNothing);

      await tapHome(tester, 'homeSetAssignments');
      await tester.tap(find.byType(MenuItemButton).first);
      await tester.pumpAndSettle();
      expect(find.byType(StudentProgressScreen), findsOneWidget);
    });
  });

  group('waiting for staff', () {
    testWidgets('one entry opens its page', (tester) async {
      await showHome(tester, 'staff-normal');
      expect(
          homeWords(tester, 'homeWaiting'), contains('5 أمور تحتاج إلى ردك'));
      expect(homeWords(tester, 'homeAssessments'), '2\nسورتان بانتظار تقييمك');
      await tapHome(tester, 'homeJoinRequests');
      expect(find.byType(CircleJoinRequestsScreen), findsOneWidget);
    });

    testWidgets('one excuse opens itself, several open the list of the circle',
        (tester) async {
      await showHome(tester, 'staff-normal');
      await tapHome(tester, 'homeExcuses');
      expect(find.byType(ExcuseReviewScreen), findsOneWidget);
      await tester.pumpWidget(const SizedBox());

      await showHome(tester, 'staff-normal', change: (answer) {
        final excuses =
            homePart(answer, 'circles', 'waiting')['excuses'] as List<dynamic>;
        (excuses.single as HomeJson)
          ..remove('request_id')
          ..['count'] = 3;
      });
      await tapHome(tester, 'homeExcuses');
      expect(find.byType(CircleExcusesScreen), findsOneWidget);
    });

    testWidgets('several entries open a small menu, each with its page',
        (tester) async {
      await showHome(tester, 'staff-normal', app: englishHome);
      await tapHome(tester, 'homeAssessments');
      expect(find.textContaining('أنس'), findsOneWidget);
      await tester.tap(find.byType(MenuItemButton).last);
      await tester.pumpAndSettle();
      expect(find.byType(SurahDetailScreen), findsOneWidget);
    });

    testWidgets('one student has an assignment or not, in the singular',
        (tester) async {
      await showHome(tester, 'staff-normal', app: englishHome,
          change: (answer) {
        final readiness = homePart(answer, 'circles', 'readiness');
        readiness['student_count'] = 1;
        readiness['without_assignment'] =
            (readiness['without_assignment'] as List<dynamic>).take(1).toList();
      });
      expect(homeWords(tester, 'homeSession'),
          contains('0 of 1 student has an assignment'));
    });

    testWidgets('a kind without entries is left out', (tester) async {
      await showHome(tester, 'staff-normal',
          change: (answer) =>
              homePart(answer, 'circles', 'waiting')['excuses'] = <dynamic>[]);
      expect(homeKey('homeExcuses'), findsNothing);
      expect(
          homeWords(tester, 'homeWaiting'), contains('4 أمور تحتاج إلى ردك'));
    });

    for (final (example, words) in [
      ('staff-quiet', 'رددت على كل الطلبات والأعذار، وقيّمت كل السور.'),
      ('supervisor-quiet', 'رددت على كل الطلبات والأعذار.'),
    ]) {
      testWidgets('nothing waiting in $example says what is done',
          (tester) async {
        await showHome(tester, example);
        expect(homeWords(tester, 'homeNothingWaiting'),
            endsWith('لا شيء بانتظارك\n$words'));
      });
    }
  });

  group('learning cards', () {
    testWidgets('say what the sample says, and open their pages',
        (tester) async {
      final labels = {
        'homeMilestone': ('بقي 6 آيات وتكمل سورة المعارج', SurahDetailScreen),
        'homeImprovement': ('تحسّنت في سورة القلم', RecitationDetailScreen),
        'homeRevision': ('سورتان لم تراجعهما منذ 30 يومًا', QuranMap),
        'homeJourney': ('أتممت تلاوة جزء عمّ، وبدأت في جزأين', QuranMap),
      };
      await showHome(tester, 'student-normal');
      for (final MapEntry(key: key, value: (words, page)) in labels.entries) {
        expect(homeWords(tester, key), contains(words));
        await tapHome(tester, key);
        if (page == QuranMap) {
          expect(find.byType(MyProgressScreen), findsOneWidget);
          expect(
              tester
                  .getSemantics(homeKey('progressTab-map'))
                  .flagsCollection
                  .isSelected
                  .toString(),
              endsWith('isTrue'));
        } else {
          expect(find.byType(page), findsOneWidget);
        }
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
    });

    testWidgets('a weak grade comes first, without blame, then the proof',
        (tester) async {
      await showHome(tester, 'student-weak-grade');
      final words = homeWords(tester, 'homeWeakGrade');
      expect(words, contains('راجعه قبل جلسة الغد'));
      expect(words, contains('القلم 34–52 تحتاج إلى مراجعة'));
      expect(words, contains('22 ديسمبر'));
      expect(words, contains('معلمك: راجع المدود في الآيات الأخيرة.'));
      expect(homeWords(tester, 'homeProof'),
          'سورة نوح بدأتها بدرجة «إعادة»، وأصبحت «ممتاز»');
      expect(homeKey('homeJourney'), findsNothing);
      expect(tester.getTopLeft(homeKey('homeWeakGrade')).dy,
          lessThan(tester.getTopLeft(homeKey('homeMilestone')).dy));
    });

    testWidgets('a weak grade without a planned session has a short title',
        (tester) async {
      await showHome(tester, 'student-weak-grade',
          app: englishHome,
          change: (answer) =>
              (answer['learning'] as HomeJson).remove('session'));
      expect(homeWords(tester, 'homeWeakGrade'), startsWith('Review it\n'));
    });

    for (final (words, change) in <(String, void Function(HomeJson))>[
      (
        "Review before today's session",
        (session) => session['starts_at'] = '2027-01-07T19:00:00Z'
      ),
      (
        'Review before the next session',
        (session) => session['starts_at'] = '2027-01-14T19:00:00Z'
      ),
      (
        'Review it',
        (session) => session
          ..['state'] = 'live'
          ..['session_id'] = 'session-7'
          ..remove('ends_at')
      ),
    ]) {
      testWidgets('a weak grade can say "$words"', (tester) async {
        await showHome(tester, 'student-weak-grade',
            app: englishHome,
            change: (answer) =>
                change(homePart(answer, 'learning', 'session')));
        expect(homeWords(tester, 'homeWeakGrade'), startsWith('$words\n'));
        await tester.pumpWidget(const SizedBox());
      });
    }

    testWidgets('one tile alone takes the full width with more to say',
        (tester) async {
      await showHome(tester, 'student-normal',
          app: englishHome,
          change: (answer) =>
              (answer['learning'] as HomeJson).remove('revision'));
      final words = homeWords(tester, 'homeImprovement');
      expect(words, contains('The same passage over time'));
      expect(words, contains('You improved in Al-Qalam 34–52'));
      expect(tester.getSize(homeKey('homeImprovement')).width,
          tester.getSize(homeKey('homeMilestone')).width);
    });

    testWidgets('a Surah under half recited says how much was recited',
        (tester) async {
      await showHome(tester, 'student-normal',
          app: englishHome,
          change: (answer) =>
              homePart(answer, 'learning', 'milestone')['covered_ayahs'] = 21);
      expect(homeWords(tester, 'homeMilestone'),
          contains("21 Ayahs recited of Al-Maarij"));
    });

    testWidgets('a Surah half recited says what is left', (tester) async {
      await showHome(tester, 'student-normal',
          app: englishHome,
          change: (answer) =>
              homePart(answer, 'learning', 'milestone')['covered_ayahs'] = 22);
      expect(homeWords(tester, 'homeMilestone'),
          contains('22 Ayahs left to complete Al-Maarij'));
    });

    for (final (grades, shown) in [
      (['repeat', 'acceptable', 'good'], ['Repeat', 'Good']),
      (['excellent', 'repeat', 'acceptable'], ['Repeat', 'Acceptable']),
    ]) {
      testWidgets('after $grades the improvement tile shows $shown',
          (tester) async {
        await showHome(tester, 'student-normal', app: englishHome,
            change: (answer) {
          final steps = homePart(answer, 'learning', 'improvement')['steps']
              as List<dynamic>;
          for (final (index, grade) in grades.indexed) {
            (steps[index] as HomeJson)['grade'] = grade;
          }
        });
        expect(homeWords(tester, 'homeImprovement'),
            endsWith('\n${shown.join('\n')}'));
      });
    }

    testWidgets('a weak grade before a session today says so in Arabic',
        (tester) async {
      await showHome(tester, 'student-weak-grade',
          change: (answer) =>
              homePart(answer, 'learning', 'session')['starts_at'] =
                  '2027-01-07T19:00:00Z');
      expect(homeWords(tester, 'homeWeakGrade'),
          startsWith('راجعه قبل جلسة اليوم\n'));
    });

    testWidgets('a Surah of 4 Ayahs counts them in the plural', (tester) async {
      await showHome(tester, 'student-normal', change: (answer) {
        homePart(answer, 'learning', 'milestone')
          ..['surah_id'] = 112
          ..['ayah_count'] = 4
          ..['covered_ayahs'] = 3;
      });
      expect(homeWords(tester, 'homeMilestone'), contains('تلوت 3 من 4 آيات'));
    });

    testWidgets('a long Surah has a bar instead of a mark for each Ayah',
        (tester) async {
      await showHome(tester, 'student-normal', change: (answer) {
        homePart(answer, 'learning', 'milestone')
          ..['surah_id'] = 2
          ..['ayah_count'] = 286
          ..['covered_ayahs'] = 200;
      });
      expect(
          find.descendant(
              of: homeKey('homeMilestone'),
              matching: find.byType(LinearProgressIndicator)),
          findsOneWidget);
    });

    testWidgets('a student with nothing recorded sees only the promise',
        (tester) async {
      await showHome(tester, 'student-normal', change: (answer) {
        final learning = answer['learning'] as HomeJson;
        for (final card in ['improvement', 'milestone', 'revision']) {
          learning.remove(card);
        }
        (learning['journey'] as HomeJson)['juz'] = List.filled(30, 0);
      });
      expect(homeWords(tester, 'homeJourney'),
          contains('أول تلاوة تلوّن أول جزء هنا'));
      expect(homeKey('homeMilestone'), findsNothing);
      expect(homeKey('homeRevision'), findsNothing);
    });
  });

  group('circles tiles', () {
    testWidgets('the last sessions open the summary of the latest',
        (tester) async {
      await showHome(tester, 'staff-normal');
      expect(homeWords(tester, 'homeLastSessions'),
          contains('تلا 8 من 10، أعلى عدد'));
      await tapHome(tester, 'homeLastSessions');
      expect(find.byType(AttendanceScreen), findsOneWidget);
    });

    testWidgets('reads out who recited of those who attended', (tester) async {
      final semantics = tester.ensureSemantics();
      await showHome(tester, 'staff-normal', app: englishHome);
      expect(
          find.bySemanticsLabel(RegExp('Recited of those who attended, '
              r'oldest first: 6 of 9, 6 of 8, 7 of 10')),
          findsOneWidget);
      semantics.dispose();
    });

    // The latest has 8, against the one before and the first.
    for (final fromEnd in [2, 6]) {
      testWidgets('8 students again are not a new high, $fromEnd from the end',
          (tester) async {
        await showHome(tester, 'staff-normal', app: englishHome,
            change: (answer) {
          final sessions =
              homePart(answer, 'circles', 'last_sessions')['sessions']
                  as List<dynamic>;
          (sessions[sessions.length - fromEnd] as HomeJson)['recited'] = 8;
        });
        expect(
            homeWords(tester, 'homeLastSessions'), contains('8 of 10 recited'));
        expect(
            homeWords(tester, 'homeLastSessions'), isNot(contains('new high')));
      });
    }

    testWidgets('who needs you names the longest first, and opens each',
        (tester) async {
      await showHome(tester, 'staff-normal');
      final words = homeWords(tester, 'homeNeedsYou');
      expect(words, contains('آخر تلاوة: يوسف، قبل 23 يومًا'));
      expect(words, contains('أيضًا: عمر وليان'));
      await tapHome(tester, 'homeNeedsYou');
      expect(find.byType(MenuItemButton), findsNWidgets(3));
      final first = tester.widget<RichText>(find.descendant(
          of: find.byType(MenuItemButton).first,
          matching: find.byType(RichText)));
      expect(plainHomeWords(first.text.toPlainText()), 'يوسف، حلقة النور');
      await tester.tap(find.byType(MenuItemButton).first);
      await tester.pumpAndSettle();
      expect(find.byType(StudentProgressScreen), findsOneWidget);
    });

    testWidgets('a student who never recited counts from joining',
        (tester) async {
      await showHome(tester, 'staff-normal',
          app: englishHome,
          change: (answer) => (answer['circles'] as HomeJson)['needs_you'] = [
                ((answer['circles'] as HomeJson)['needs_you'] as List).last
              ]);
      expect(homeWords(tester, 'homeNeedsYou'),
          contains('ليان: no recitation since joining 14 days ago'));
    });

    testWidgets('two students have their own verb in good news',
        (tester) async {
      await showHome(tester, 'staff-quiet', change: (answer) {
        final news = homePart(answer, 'circles', 'good_news');
        news['student_count'] = 2;
        (news['students'] as List<dynamic>).removeLast();
      });
      expect(homeWords(tester, 'homeGoodNews'),
          contains('طالبان أتمّا سورة هذا الأسبوع'));
    });

    testWidgets('good news of one student names the Surah', (tester) async {
      await showHome(tester, 'staff-quiet', app: englishHome, change: (answer) {
        final news = homePart(answer, 'circles', 'good_news');
        news['student_count'] = 1;
        news['students'] = [(news['students'] as List<dynamic>).first];
      });
      expect(homeWords(tester, 'homeGoodNews'),
          'Good news\nمريم completed An-Naba this week');
    });

    testWidgets('good news takes the place of an empty list', (tester) async {
      await showHome(tester, 'staff-quiet');
      expect(homeKey('homeNeedsYou'), findsNothing);
      expect(homeWords(tester, 'homeGoodNews'),
          contains('3 طلاب أتموا سورة هذا الأسبوع\nمريم، وأنس، وهدى'));
      await tapHome(tester, 'homeGoodNews');
      if (find.byType(MenuItemButton).evaluate().isNotEmpty) {
        await tester.tap(find.byType(MenuItemButton).first);
        await tester.pumpAndSettle();
      }
      expect(find.byType(CircleProgressScreen), findsOneWidget);
    });
  });

  group('both roles', () {
    testWidgets('start with the circles, switch at once, and remember it',
        (tester) async {
      final server = await showHome(tester, 'both-normal');
      expect(homeKey('homeWaiting'), findsOneWidget);
      await tapHome(tester, 'homeSide-learning');
      expect(homeKey('homeWaiting'), findsNothing);
      expect(homeKey('homeMilestone'), findsOneWidget);
      expect(server.reads, 1);
      await tester.pumpWidget(const SizedBox());

      await showHome(tester, 'both-normal');
      expect(homeKey('homeMilestone'), findsOneWidget);
      expect(await const FlutterSecureStorage().readAll(),
          {'halaqaty_home_side_user-1': 'learning'});
    });

    testWidgets('the hidden side says that its session is live',
        (tester) async {
      await showHome(tester, 'both-normal',
          app: englishHome,
          change: (answer) => (answer['learning'] as HomeJson)['session'] =
              homePart(homeExample('student-live'), 'learning', 'session'));
      expect(homeWords(tester, 'homeSide-learning'), 'My learning\nNow');
      await tapHome(tester, 'homeSide-learning');
      expect(homeKey('homeHiddenSideLive'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a slow read of the remembered side shows no other side first',
        (tester) async {
      final read = Completer<String?>();
      await showHome(tester, 'both-normal',
          settles: false,
          app: (server) => HomeTestApp(server, overrides: [
                flutterSecureStorageProvider
                    .overrideWithValue(_SlowStorage(read.future)),
              ]));
      await tester.pump(const Duration(seconds: 1));
      expect(homeKey('homeLoading'), findsOneWidget);
      expect(homeKey('homeSession'), findsNothing);

      read.complete('learning');
      await tester.pumpAndSettle();
      expect(homeKey('homeMilestone'), findsOneWidget);
    });

    testWidgets('a read without an answer opens the circles, also if it comes',
        (tester) async {
      final read = Completer<String?>();
      await showHome(tester, 'both-normal',
          settles: false,
          app: (server) => HomeTestApp(server, overrides: [
                flutterSecureStorageProvider
                    .overrideWithValue(_SlowStorage(read.future)),
              ]));
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(homeKey('homeWaiting'), findsOneWidget);

      read.complete('learning');
      await tester.pumpAndSettle();
      expect(homeKey('homeWaiting'), findsOneWidget);
    });

    testWidgets('a person with one role does not wait for the side',
        (tester) async {
      await showHome(tester, 'student-normal',
          settles: false,
          app: (server) => HomeTestApp(server, overrides: [
                flutterSecureStorageProvider.overrideWithValue(
                    _SlowStorage(Completer<String?>().future)),
              ]));
      await tester.pump(const Duration(milliseconds: 100));
      expect(homeKey('homeSession'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('another account sees its own data on its own side',
        (tester) async {
      FlutterSecureStorage.setMockInitialValues(
          {'halaqaty_home_side_user-1': 'learning'});
      late final HomeTestApp app;
      final server = await showHome(tester, 'both-normal',
          app: (server) => app = HomeTestApp(server));
      expect(homeKey('homeMilestone'), findsOneWidget);

      server.hold();
      app.auth
        ..becomeAuthenticated('session-2')
        ..learnUser(homeUser(id: 'user-2', name: 'منى'));
      await tester.pump();
      await tester.pump();
      expect(homeKey('homeSession'), findsNothing);

      server.release();
      await tester.pumpAndSettle();
      expect(homeWords(tester, 'homeGreeting'), 'أهلاً، منى');
      expect(homeKey('homeWaiting'), findsOneWidget);
    });

    testWidgets('one role has no switch', (tester) async {
      await showHome(tester, 'staff-normal');
      expect(homeKey('homeSide-learning'), findsNothing);
    });
  });

  group('without a circle', () {
    testWidgets('three ways to begin', (tester) async {
      for (final (key, page) in [
        ('homeInviteLink', CircleJoinScreen),
        ('homeCreateCircle', CreateCircleScreen),
        ('homeDiscover', CircleDiscoveryScreen),
      ]) {
        await showHome(tester, 'new-account');
        await tapHome(tester, key);
        expect(find.byType(page), findsOneWidget);
        if (page == CircleDiscoveryScreen) {
          final tabs = tester.widget<TabBar>(find.byType(TabBar));
          expect(tabs.tabs, hasLength(2));
          expect(
              DefaultTabController.of(tester.element(find.byType(TabBar)))
                  .index,
              1);
        }
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a waiting invitation and request come first', (tester) async {
      await showHome(tester, 'new-account',
          change: (answer) => (answer['start'] as HomeJson)
            ..['invitations'] = 2
            ..['join_requests'] = 1);
      expect(homeWords(tester, 'homeInvitations'), 'لديك دعوتان');
      expect(
          homeWords(tester, 'homeOwnJoinRequests'), 'طلب انضمام بانتظار الرد');
      expect(tester.getTopLeft(homeKey('homeInvitations')).dy,
          lessThan(tester.getTopLeft(homeKey('homeDiscover')).dy));
      await tapHome(tester, 'homeInvitations');
      expect(find.byType(CircleInvitationInboxScreen), findsOneWidget);
    });
  });

  group('loading', () {
    testWidgets('shows shapes, then an error to try again, then Home',
        (tester) async {
      final server = HomeServer(null)..hold();
      final app = HomeTestApp(server);
      await tester.pumpWidget(app.widget());
      await tester.pump();
      expect(homeKey('homeLoading'), findsOneWidget);

      server.release();
      await tester.pumpAndSettle();
      expect(
          homeWords(tester, 'homeLoadError'), contains('تعذّر تحميل الرئيسية'));

      server.answer = homeExample('student-normal');
      await tapHome(tester, 'homeRetry');
      expect(homeKey('homeLoadError'), findsNothing);
      expect(homeKey('homeSession'), findsOneWidget);
    });

    testWidgets('a failed pull keeps the data with a line about it',
        (tester) async {
      final server = await showHome(tester, 'student-normal');
      server.answer = null;
      await tester.fling(homeKey('homeSession'), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();
      expect(server.reads, 2);
      expect(
          homeWords(tester, 'homeOutdated'), 'قد لا تكون هذه البيانات محدّثة');
      expect(homeKey('homeSession'), findsOneWidget);
    });

    testWidgets(
        'loads again on return from a page, from another tab, and from '
        'another app', (tester) async {
      final server = await showHome(tester, 'staff-normal');
      await tapHome(tester, 'homeExcuses');
      sendHomeNotice(tester);
      await tester.pump(const Duration(minutes: 1));
      expect(server.reads, 1);
      server.answer = homeExample('staff-quiet');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(server.reads, 2);
      expect(homeKey('homeNothingWaiting'), findsOneWidget);

      await tester.tap(find.text('حسابي'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('الرئيسية'));
      await tester.pumpAndSettle();
      expect(server.reads, 3);

      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(server.reads, 4);
    });

    testWidgets('a live session asks for nothing while Home is covered',
        (tester) async {
      final server = await showHome(tester, 'student-live');
      await tester.pump(const Duration(minutes: 1));
      expect(server.reads, 2);
      await tester.tap(find.byTooltip('التقويم'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(minutes: 10));
      expect(server.reads, 2);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a menu over Home does not load it again', (tester) async {
      final server = await showHome(tester, 'staff-normal');
      await tapHome(tester, 'homeNeedsYou');
      await tester.tapAt(const Offset(5, 300));
      await tester.pumpAndSettle();
      expect(server.reads, 1);
    });
  });

  group('fits one screen', () {
    for (final (words, example, change) in _tallStates) {
      for (final rtl in [true, false]) {
        testWidgets('$words, ${rtl ? 'Arabic' : 'English'}', (tester) async {
          await useSmallPhone(tester);
          useHomePhone(tester, const Size(390, 844));
          await showHome(tester, example,
              change: change, app: (server) => HomeTestApp(server, rtl: rtl));
          expect(_scrolling(tester), 0);
          expect(_goldButtons(tester), hasLength(1));
          await tester.pumpWidget(const SizedBox());

          useHomePhone(tester, smallPhone);
          await showHome(tester, example,
              change: change,
              app: (server) => HomeTestApp(server, rtl: rtl, textScale: 2));
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
        });
      }
    }

    for (final rtl in [true, false]) {
      testWidgets('an accepted excuse, ${rtl ? 'Arabic' : 'English'}',
          (tester) async {
        await useSmallPhone(tester);
        useHomePhone(tester, const Size(390, 844));
        for (final example in ['student-normal', 'student-weak-grade']) {
          await showHome(tester, example,
              change: (answer) =>
                  homePart(answer, 'learning', 'session')['excuse_status'] =
                      'approved',
              app: (server) => HomeTestApp(server, rtl: rtl));
          expect(_scrolling(tester), 0);
          await tester.pumpWidget(const SizedBox());
        }
      });
    }
  });

  group('every example', () {
    for (final name in homeExamples.keys) {
      for (final rtl in [true, false]) {
        final language = rtl ? 'Arabic' : 'English';

        testWidgets('$name in $language fits one screen with one gold button',
            (tester) async {
          await useSmallPhone(tester);
          useHomePhone(tester, const Size(390, 844));
          await showHome(tester, name,
              app: (server) => HomeTestApp(server, rtl: rtl));
          for (final side in ['circles', 'learning']) {
            if (homeKey('homeSide-$side').evaluate().isNotEmpty) {
              await tapHome(tester, 'homeSide-$side');
            }
            expect(_scrolling(tester), 0, reason: side);
            expect(_goldButtons(tester).length, lessThanOrEqualTo(1));
          }
          await tester.pumpWidget(const SizedBox());
        });

        testWidgets('$name in $language cuts nothing off with large text',
            (tester) async {
          await useSmallPhone(tester);
          for (final (size, textScale) in [
            (const Size(360, 640), 1.3),
            (const Size(320, 640), 2.0),
          ]) {
            useHomePhone(tester, size);
            await showHome(tester, name,
                app: (server) =>
                    HomeTestApp(server, rtl: rtl, textScale: textScale));
            for (final side in ['circles', 'learning']) {
              if (homeKey('homeSide-$side').evaluate().isNotEmpty) {
                await tapHome(tester, 'homeSide-$side');
              }
              expect(tester.takeException(), isNull);
            }
            await tester.pumpWidget(const SizedBox());
          }
        });
      }

      for (final brightness in Brightness.values) {
        testWidgets('$name is easy to press and read, ${brightness.name}',
            (tester) async {
          final semantics = tester.ensureSemantics();
          await useSmallPhone(tester);
          useHomePhone(tester, const Size(390, 844));
          await showHome(tester, name,
              app: (server) => HomeTestApp(server, brightness: brightness));
          for (final side in ['circles', 'learning']) {
            if (homeKey('homeSide-$side').evaluate().isNotEmpty) {
              await tapHome(tester, 'homeSide-$side');
            }
            await expectLater(
                tester, meetsGuideline(androidTapTargetGuideline));
            await expectLater(
                tester, meetsGuideline(labeledTapTargetGuideline));
            await expectLater(tester, meetsGuideline(textContrastGuideline));
          }
          await tester.pumpWidget(const SizedBox());
          semantics.dispose();
        });
      }
    }
  });

  testWidgets('a card is one button that reads its words and its chart',
      (tester) async {
    final semantics = tester.ensureSemantics();
    await showHome(tester, 'student-normal', app: englishHome);
    final journey = tester.getSemantics(find
        .descendant(
            of: homeKey('homeJourney'), matching: find.byType(MergeSemantics))
        .first);
    expect(journey.flagsCollection.isButton, isTrue);
    expect(journey.label, contains('Your journey'));
    expect(journey.label, contains('Juz Amma complete, 2 more started'));
    expect(journey.label,
        contains("Juz' 1 at 60%, Juz' 29 at 35%, Juz' 30 complete"));

    final revision = tester.getSemantics(find
        .descendant(
            of: homeKey('homeRevision'), matching: find.byType(MergeSemantics))
        .first);
    expect(
        revision.label,
        contains('Surahs by days since last revision: 14 up to 7, 9 up to 14, '
            '7 up to 21, 5 up to 30, 2 over 30'));
    semantics.dispose();
  });

  testWidgets('a long name ends with dots at its full size', (tester) async {
    await useSmallPhone(tester);
    Future<double> heightFor(String name) async {
      await showHome(tester, 'student-normal',
          app: (server) => HomeTestApp(server, name: name));
      // A shrunk text would be lower on screen, not in its own size.
      return tester.getRect(homeKey('homeGreeting')).height;
    }

    final short = await heightFor('علي');
    await tester.pumpWidget(const SizedBox());
    expect(await heightFor('عبد الرحمن ' * 6), short);
    final greeting = find.descendant(
        of: homeKey('homeGreeting'), matching: find.byType(RichText));
    final paragraph = tester.renderObject<RenderParagraph>(greeting);
    expect(paragraph.didExceedMaxLines, isTrue);
    expect(paragraph.overflow, TextOverflow.ellipsis);
  });

  testWidgets('dark Home takes its colours from the dark theme',
      (tester) async {
    await showHome(tester, 'student-normal',
        app: (server) => HomeTestApp(server, brightness: Brightness.dark));
    final block = tester.widget<Container>(homeKey('homeSession'));
    expect((block.decoration! as BoxDecoration).color,
        HalaqatyColors.homeSessionDark);
  });
}
