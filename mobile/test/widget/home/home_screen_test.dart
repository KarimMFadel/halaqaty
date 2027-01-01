import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/attendance_screen.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/circle_excuses_screen.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/excuse_review_screen.dart';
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

typedef _Json = Map<String, dynamic>;

/// Shows the example [name] after [change].
Future<HomeServer> _show(
  WidgetTester tester,
  String name, {
  void Function(_Json answer)? change,
  HomeTestApp Function(HomeServer server)? app,
}) async {
  final answer = homeExample(name);
  change?.call(answer);
  final server = HomeServer(answer);
  await (app?.call(server) ?? HomeTestApp(server)).pump(tester);
  return server;
}

HomeTestApp _english(HomeServer server) => HomeTestApp(server, rtl: false);

Finder _key(String key) => find.byKey(Key(key));

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(_key(key));
  await tester.pumpAndSettle();
  await tester.tap(_key(key));
  await tester.pumpAndSettle();
}

/// The words of the widget with [key], with the marks that keep names in
/// order taken out.
String _words(WidgetTester tester, String key) => tester
    .widgetList<RichText>(
        find.descendant(of: _key(key), matching: find.byType(RichText)))
    .map((text) => text.text
        .toPlainText(includePlaceholders: false)
        // Icons are letters of their own font.
        .replaceAll(RegExp('[\u2060\u2066-\u2069\uE000-\uF8FF]'), ''))
    .where((words) => words.isNotEmpty)
    .join('\n');

String _countdown(WidgetTester tester) => tester
    .widget<Text>(_key('homeCountdown'))
    .textSpan!
    .toPlainText()
    .replaceAll(RegExp(' +'), ' ');

Iterable<SessionButton> _goldButtons(WidgetTester tester) => tester
    .widgetList<SessionButton>(find.byType(SessionButton))
    .where((button) => button.isGold);

_Json _part(_Json answer, String side, String name) =>
    (answer[side] as _Json)[name] as _Json;

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  group('session block', () {
    testWidgets('says how long is left, where, when, and what to prepare',
        (tester) async {
      await _show(tester, 'student-normal');
      expect(_countdown(tester), 'بعد 23 ساعة');
      final words = _words(tester, 'homeSession');
      expect(words, contains('حلقة الفجر، غدًا 5:00\u00A0م'));
      expect(words, contains('الملك 23–30 حفظ جديد'));
      expect(words, contains('والقلم 1–33 مراجعة قريبة'));
      expect(words, contains('بها تكتمل تلاوتك لسورة الملك'));

      await _tap(tester, 'homeOpenAssignment');
      expect(find.byType(MyProgressScreen), findsOneWidget);
    });

    testWidgets('counts down by itself, from hours to minutes to the start',
        (tester) async {
      final server = await _show(tester, 'student-normal', app: _english);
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
      expect(_words(tester, 'homeSession'), contains('today 5:00\u00A0PM'));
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
        await _show(tester, 'student-normal',
            change: (answer) =>
                _part(answer, 'learning', 'session')['starts_at'] = startsAt);
        expect(_countdown(tester), words);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('is not announced again when the countdown changes',
        (tester) async {
      final semantics = tester.ensureSemantics();
      await _show(tester, 'student-normal', app: _english);
      expect(
          tester
              .getSemantics(_key('homeCountdown'))
              .flagsCollection
              .isLiveRegion,
          isFalse);
      semantics.dispose();
    });

    testWidgets('a session far away names its date', (tester) async {
      await _show(tester, 'student-normal',
          app: _english,
          change: (answer) =>
              _part(answer, 'learning', 'session')['starts_at'] =
                  '2027-02-02T15:00:00Z');
      expect(_words(tester, 'homeSession'),
          contains('Tuesday, February 2, 5:00\u00A0PM'));
    });

    for (final (example, isStaff) in [
      ('student-normal', false),
      ('staff-normal', true)
    ]) {
      testWidgets('once it is time, $example has the right button',
          (tester) async {
        await _show(tester, example, change: (answer) {
          _part(answer, isStaff ? 'circles' : 'learning', 'session')
            ..['state'] = 'due'
            ..['starts_at'] = '2027-01-07T15:50:00Z'
            ..['ends_at'] = '2027-01-07T16:50:00Z';
        });
        expect(_countdown(tester), 'حان الموعد ولم تبدأ الجلسة بعد');
        expect(_key('homeOpenAssignment'), findsNothing);
        expect(
            _key('homeOpenCalendar'), isStaff ? findsOneWidget : findsNothing);
        expect(_goldButtons(tester), hasLength(isStaff ? 1 : 0));
        if (isStaff) {
          await _tap(tester, 'homeOpenCalendar');
          expect(find.byType(CalendarScreen), findsOneWidget);
        }
        await tester.pumpWidget(const SizedBox());
      });
    }

    for (final example in ['student-live', 'staff-live']) {
      testWidgets('$example offers only to join, unless in another room',
          (tester) async {
        await _show(tester, example,
            app: (server) => HomeTestApp(server, overrides: [
                  isInLiveRoomProvider.overrideWithValue(() => true),
                ]));
        expect(_countdown(tester), 'الآن الجلسة مباشرة');
        expect(tester.widgetList(find.byType(SessionButton)), hasLength(1));

        await _tap(tester, 'homeJoin');
        expect(_key('homeAlreadyInRoom'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      });
    }

    testWidgets('without a planned session the assignment names its circle',
        (tester) async {
      await _show(tester, 'student-normal',
          change: (answer) => (answer['learning'] as _Json).remove('session'));
      expect(_countdown(tester), 'لا جلسة مقررة');
      expect(_words(tester, 'homeSession'), contains('حلقة الفجر'));
      expect(_key('homeOpenAssignment'), findsOneWidget);
    });

    testWidgets('without an assignment it says where one will appear',
        (tester) async {
      await _show(tester, 'student-quiet');
      expect(_words(tester, 'homeSession'),
          contains('لم يُحدّد واجب بعد\nيظهر هنا عندما يحدده معلمك'));
      expect(find.byType(SessionButton), findsNothing);
    });

    testWidgets('a part that was begun shows what is left', (tester) async {
      await _show(tester, 'student-normal', app: _english, change: (answer) {
        final parts =
            _part(answer, 'learning', 'assignment')['parts'] as List<dynamic>;
        (parts.first as _Json)['rest'] = {
          'surah_id': 67,
          'from_ayah': 27,
          'to_ayah': 30,
        };
      });
      expect(
          _words(tester, 'homeSession'), contains('Al-Mulk 27–30 left, new'));
    });

    for (final (example, side, action) in [
      ('student-normal', 'learning', 'homeOpenAssignment'),
      ('staff-normal', 'circles', 'homeSetAssignments'),
    ]) {
      testWidgets('of an unknown kind says nothing, but $example can prepare',
          (tester) async {
        await _show(tester, example,
            change: (answer) => _part(answer, side, 'session')
              ..['state'] = 'postponed'
              ..['excuse_status'] = 'pending'
              ..['starts_at'] = '2027-01-07T15:00:00Z');
        expect(_key('homeCountdown'), findsNothing);
        expect(_key('homeJoin'), findsNothing);
        expect(_key('homeOpenCalendar'), findsNothing);
        final words = _words(tester, 'homeSession');
        expect(words, isNot(contains('عذرك')));
        expect(words, isNot(contains('اليوم')));
        expect(_key(action), findsOneWidget);
        if (side == 'learning') expect(words, contains('حلقة الفجر'));
      });
    }

    testWidgets('does not count under another page', (tester) async {
      await _show(tester, 'student-normal', app: _english);
      String countdown() => tester
          .widget<Text>(
              find.byKey(const Key('homeCountdown'), skipOffstage: false))
          .textSpan!
          .toPlainText();

      await _tap(tester, 'homeOpenAssignment');
      final before = countdown();
      await tester.pump(const Duration(hours: 2));
      await tester.pump();
      expect(countdown(), before);
    });

    testWidgets('while live, staff join and do not set assignments',
        (tester) async {
      await _show(tester, 'staff-live',
          change: (answer) => (answer['circles'] as _Json)['readiness'] =
              _part(homeExample('staff-normal'), 'circles', 'readiness'));
      expect(_key('homeJoin'), findsOneWidget);
      expect(_key('homeSetAssignments'), findsNothing);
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
      await _show(tester, 'staff-normal', change: (answer) {
        final students =
            _part(answer, 'circles', 'readiness')['without_assignment']
                as List<dynamic>;
        for (final (index, name) in names.indexed) {
          (students[index] as _Json)['display_name'] = name;
        }
      });
      await _tap(tester, 'homeSetAssignments');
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
        expect(_words(tester, 'homeSession'), contains(name));
      }
    });

    for (final (status, words, isGold) in [
      ('pending', 'عذرك بانتظار الرد', true),
      ('approved', 'قُبل عذرك عن هذه الجلسة', false),
    ]) {
      testWidgets('an excuse that is $status shows', (tester) async {
        await _show(tester, 'student-normal',
            change: (answer) =>
                _part(answer, 'learning', 'session')['excuse_status'] = status);
        expect(_words(tester, 'homeSession'), contains(words));
        expect(_goldButtons(tester), hasLength(isGold ? 1 : 0));
        expect(_key('homeOpenAssignment'), findsOneWidget);
      });
    }

    testWidgets('staff see who is left, and open one from a small menu',
        (tester) async {
      await _show(tester, 'staff-normal');
      expect(_words(tester, 'homeSession'),
          contains('8 من 10 طلاب لهم واجب\nالباقي: ليان ويوسف'));
      await _tap(tester, 'homeSetAssignments');
      expect(find.byType(MenuItemButton), findsNWidgets(2));
      expect(find.byType(Dialog), findsNothing);

      await tester.tapAt(const Offset(5, 300));
      await tester.pumpAndSettle();
      expect(find.byType(MenuItemButton), findsNothing);

      await _tap(tester, 'homeSetAssignments');
      await tester.tap(find.byType(MenuItemButton).first);
      await tester.pumpAndSettle();
      expect(find.byType(StudentProgressScreen), findsOneWidget);
    });
  });

  group('waiting for staff', () {
    testWidgets('one entry opens its page', (tester) async {
      await _show(tester, 'staff-normal');
      expect(_words(tester, 'homeWaiting'), contains('5 أمور تحتاج إلى ردك'));
      expect(_words(tester, 'homeAssessments'), '2\nسورتان بانتظار تقييمك');
      await _tap(tester, 'homeJoinRequests');
      expect(find.byType(CircleJoinRequestsScreen), findsOneWidget);
    });

    testWidgets('one excuse opens itself, several open the list of the circle',
        (tester) async {
      await _show(tester, 'staff-normal');
      await _tap(tester, 'homeExcuses');
      expect(find.byType(ExcuseReviewScreen), findsOneWidget);
      await tester.pumpWidget(const SizedBox());

      await _show(tester, 'staff-normal', change: (answer) {
        final excuses =
            _part(answer, 'circles', 'waiting')['excuses'] as List<dynamic>;
        (excuses.single as _Json)
          ..remove('request_id')
          ..['count'] = 3;
      });
      await _tap(tester, 'homeExcuses');
      expect(find.byType(CircleExcusesScreen), findsOneWidget);
    });

    testWidgets('several entries open a small menu, each with its page',
        (tester) async {
      await _show(tester, 'staff-normal', app: _english);
      await _tap(tester, 'homeAssessments');
      expect(find.textContaining('أنس'), findsOneWidget);
      await tester.tap(find.byType(MenuItemButton).last);
      await tester.pumpAndSettle();
      expect(find.byType(SurahDetailScreen), findsOneWidget);
    });

    testWidgets('a kind without entries is left out', (tester) async {
      await _show(tester, 'staff-normal',
          change: (answer) =>
              _part(answer, 'circles', 'waiting')['excuses'] = <dynamic>[]);
      expect(_key('homeExcuses'), findsNothing);
      expect(_words(tester, 'homeWaiting'), contains('4 أمور تحتاج إلى ردك'));
    });

    for (final (example, words) in [
      ('staff-quiet', 'رددت على كل الطلبات والأعذار، وقيّمت كل السور.'),
      ('supervisor-quiet', 'رددت على كل الطلبات والأعذار.'),
    ]) {
      testWidgets('nothing waiting in $example says what is done',
          (tester) async {
        await _show(tester, example);
        expect(_words(tester, 'homeNothingWaiting'),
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
      await _show(tester, 'student-normal');
      for (final MapEntry(key: key, value: (words, page)) in labels.entries) {
        expect(_words(tester, key), contains(words));
        await _tap(tester, key);
        if (page == QuranMap) {
          expect(find.byType(MyProgressScreen), findsOneWidget);
          expect(
              tester
                  .getSemantics(_key('progressTab-map'))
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
      await _show(tester, 'student-weak-grade');
      final words = _words(tester, 'homeWeakGrade');
      expect(words, contains('راجعه قبل جلسة الغد'));
      expect(words, contains('القلم 34–52 تحتاج إلى مراجعة'));
      expect(words, contains('22 ديسمبر'));
      expect(words, contains('معلمك: راجع المدود في الآيات الأخيرة.'));
      expect(_words(tester, 'homeProof'),
          'سورة نوح بدأتها بدرجة «إعادة»، وأصبحت «ممتاز»');
      expect(_key('homeJourney'), findsNothing);
      expect(tester.getTopLeft(_key('homeWeakGrade')).dy,
          lessThan(tester.getTopLeft(_key('homeMilestone')).dy));
    });

    testWidgets('a weak grade without a planned session has a short title',
        (tester) async {
      await _show(tester, 'student-weak-grade',
          app: _english,
          change: (answer) => (answer['learning'] as _Json).remove('session'));
      expect(_words(tester, 'homeWeakGrade'), startsWith('Review it\n'));
    });

    testWidgets('one tile alone takes the full width with more to say',
        (tester) async {
      await _show(tester, 'student-normal',
          app: _english,
          change: (answer) => (answer['learning'] as _Json).remove('revision'));
      final words = _words(tester, 'homeImprovement');
      expect(words, contains('The same passage over time'));
      expect(words, contains('You improved in Al-Qalam 34–52'));
      expect(tester.getSize(_key('homeImprovement')).width,
          tester.getSize(_key('homeMilestone')).width);
    });

    testWidgets('a Surah under half recited says how much was recited',
        (tester) async {
      await _show(tester, 'student-normal',
          app: _english,
          change: (answer) =>
              _part(answer, 'learning', 'milestone')['covered_ayahs'] = 21);
      expect(_words(tester, 'homeMilestone'),
          contains("21 Ayahs recited of Al-Maarij"));
    });

    testWidgets('a Surah of 4 Ayahs counts them in the plural', (tester) async {
      await _show(tester, 'student-normal', change: (answer) {
        _part(answer, 'learning', 'milestone')
          ..['surah_id'] = 112
          ..['ayah_count'] = 4
          ..['covered_ayahs'] = 3;
      });
      expect(_words(tester, 'homeMilestone'), contains('تلوت 3 من 4 آيات'));
    });

    testWidgets('a long Surah has a bar instead of a mark for each Ayah',
        (tester) async {
      await _show(tester, 'student-normal', change: (answer) {
        _part(answer, 'learning', 'milestone')
          ..['surah_id'] = 2
          ..['ayah_count'] = 286
          ..['covered_ayahs'] = 200;
      });
      expect(
          find.descendant(
              of: _key('homeMilestone'),
              matching: find.byType(LinearProgressIndicator)),
          findsOneWidget);
    });

    testWidgets('a student with nothing recorded sees only the promise',
        (tester) async {
      await _show(tester, 'student-normal', change: (answer) {
        final learning = answer['learning'] as _Json;
        for (final card in ['improvement', 'milestone', 'revision']) {
          learning.remove(card);
        }
        (learning['journey'] as _Json)['juz'] = List.filled(30, 0);
      });
      expect(_words(tester, 'homeJourney'),
          contains('أول تلاوة تلوّن أول جزء هنا'));
      expect(_key('homeMilestone'), findsNothing);
      expect(_key('homeRevision'), findsNothing);
    });
  });

  group('circles tiles', () {
    testWidgets('the last sessions open the summary of the latest',
        (tester) async {
      await _show(tester, 'staff-normal');
      expect(_words(tester, 'homeLastSessions'),
          contains('تلا 8 من 10، أعلى عدد'));
      await _tap(tester, 'homeLastSessions');
      expect(find.byType(AttendanceScreen), findsOneWidget);
    });

    testWidgets('reads out who recited of those who attended', (tester) async {
      final semantics = tester.ensureSemantics();
      await _show(tester, 'staff-normal', app: _english);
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
        await _show(tester, 'staff-normal', app: _english, change: (answer) {
          final sessions = _part(answer, 'circles', 'last_sessions')['sessions']
              as List<dynamic>;
          (sessions[sessions.length - fromEnd] as _Json)['recited'] = 8;
        });
        expect(_words(tester, 'homeLastSessions'), contains('8 of 10 recited'));
        expect(_words(tester, 'homeLastSessions'), isNot(contains('new high')));
      });
    }

    testWidgets('who needs you names the longest first, and opens each',
        (tester) async {
      await _show(tester, 'staff-normal');
      final words = _words(tester, 'homeNeedsYou');
      expect(words, contains('آخر تلاوة: يوسف، قبل 23 يومًا'));
      expect(words, contains('أيضًا: عمر وليان'));
      await _tap(tester, 'homeNeedsYou');
      expect(find.byType(MenuItemButton), findsNWidgets(3));
      await tester.tap(find.byType(MenuItemButton).first);
      await tester.pumpAndSettle();
      expect(find.byType(StudentProgressScreen), findsOneWidget);
    });

    testWidgets('a student who never recited counts from joining',
        (tester) async {
      await _show(tester, 'staff-normal',
          app: _english,
          change: (answer) => (answer['circles'] as _Json)['needs_you'] = [
                ((answer['circles'] as _Json)['needs_you'] as List).last
              ]);
      expect(_words(tester, 'homeNeedsYou'),
          contains('ليان: no recitation since joining 14 days ago'));
    });

    testWidgets('two students have their own verb in good news',
        (tester) async {
      await _show(tester, 'staff-quiet', change: (answer) {
        final news = _part(answer, 'circles', 'good_news');
        news['student_count'] = 2;
        (news['students'] as List<dynamic>).removeLast();
      });
      expect(_words(tester, 'homeGoodNews'),
          contains('طالبان أتمّا سورة هذا الأسبوع'));
    });

    testWidgets('good news takes the place of an empty list', (tester) async {
      await _show(tester, 'staff-quiet');
      expect(_key('homeNeedsYou'), findsNothing);
      expect(_words(tester, 'homeGoodNews'),
          contains('3 طلاب أتموا سورة هذا الأسبوع\nمريم، وأنس، وهدى'));
      await _tap(tester, 'homeGoodNews');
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
      final server = await _show(tester, 'both-normal');
      expect(_key('homeWaiting'), findsOneWidget);
      await _tap(tester, 'homeSide-learning');
      expect(_key('homeWaiting'), findsNothing);
      expect(_key('homeMilestone'), findsOneWidget);
      expect(server.reads, 1);
      await tester.pumpWidget(const SizedBox());

      await _show(tester, 'both-normal');
      expect(_key('homeMilestone'), findsOneWidget);
      expect(await const FlutterSecureStorage().readAll(),
          {'halaqaty_home_side_user-1': 'learning'});
    });

    testWidgets('the hidden side says that its session is live',
        (tester) async {
      await _show(tester, 'both-normal',
          app: _english,
          change: (answer) => (answer['learning'] as _Json)['session'] =
              _part(homeExample('student-live'), 'learning', 'session'));
      expect(_words(tester, 'homeSide-learning'), 'My learning\nNow');
      await _tap(tester, 'homeSide-learning');
      expect(_key('homeHiddenSideLive'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('one role has no switch', (tester) async {
      await _show(tester, 'staff-normal');
      expect(_key('homeSide-learning'), findsNothing);
    });
  });

  group('without a circle', () {
    testWidgets('three ways to begin', (tester) async {
      for (final (key, page) in [
        ('homeInviteLink', CircleJoinScreen),
        ('homeCreateCircle', CreateCircleScreen),
        ('homeDiscover', CircleDiscoveryScreen),
      ]) {
        await _show(tester, 'new-account');
        await _tap(tester, key);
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
      await _show(tester, 'new-account',
          change: (answer) => (answer['start'] as _Json)
            ..['invitations'] = 2
            ..['join_requests'] = 1);
      expect(_words(tester, 'homeInvitations'), 'لديك دعوتان');
      expect(_words(tester, 'homeOwnJoinRequests'), 'طلب انضمام بانتظار الرد');
      expect(tester.getTopLeft(_key('homeInvitations')).dy,
          lessThan(tester.getTopLeft(_key('homeDiscover')).dy));
      await _tap(tester, 'homeInvitations');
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
      expect(_key('homeLoading'), findsOneWidget);

      server.release();
      await tester.pumpAndSettle();
      expect(_words(tester, 'homeLoadError'), contains('تعذّر تحميل الرئيسية'));

      server.answer = homeExample('student-normal');
      await _tap(tester, 'homeRetry');
      expect(_key('homeLoadError'), findsNothing);
      expect(_key('homeSession'), findsOneWidget);
    });

    testWidgets('a failed pull keeps the data with a line about it',
        (tester) async {
      final server = await _show(tester, 'student-normal');
      server.answer = null;
      await tester.fling(_key('homeSession'), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();
      expect(server.reads, 2);
      expect(_words(tester, 'homeOutdated'), 'قد لا تكون هذه البيانات محدّثة');
      expect(_key('homeSession'), findsOneWidget);
    });

    testWidgets(
        'loads again on return from a page, from another tab, and from '
        'another app', (tester) async {
      final server = await _show(tester, 'staff-normal');
      await _tap(tester, 'homeExcuses');
      sendHomeNotice(tester);
      await tester.pump(const Duration(minutes: 1));
      expect(server.reads, 1);
      server.answer = homeExample('staff-quiet');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(server.reads, 2);
      expect(_key('homeNothingWaiting'), findsOneWidget);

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

    testWidgets('a menu over Home does not load it again', (tester) async {
      final server = await _show(tester, 'staff-normal');
      await _tap(tester, 'homeNeedsYou');
      await tester.tapAt(const Offset(5, 300));
      await tester.pumpAndSettle();
      expect(server.reads, 1);
    });
  });

  group('every example', () {
    for (final name in homeExamples.keys) {
      for (final rtl in [true, false]) {
        final language = rtl ? 'Arabic' : 'English';

        testWidgets('$name in $language fits one screen with one gold button',
            (tester) async {
          await useSmallPhone(tester);
          useHomePhone(tester, const Size(390, 844));
          await _show(tester, name,
              app: (server) => HomeTestApp(server, rtl: rtl));
          for (final side in ['circles', 'learning']) {
            if (_key('homeSide-$side').evaluate().isNotEmpty) {
              await _tap(tester, 'homeSide-$side');
            }
            final position = tester
                .state<ScrollableState>(find
                    .descendant(
                        of: _key('homeList'), matching: find.byType(Scrollable))
                    .first)
                .position;
            expect(position.maxScrollExtent, 0, reason: side);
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
            await _show(tester, name,
                app: (server) =>
                    HomeTestApp(server, rtl: rtl, textScale: textScale));
            for (final side in ['circles', 'learning']) {
              if (_key('homeSide-$side').evaluate().isNotEmpty) {
                await _tap(tester, 'homeSide-$side');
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
          await _show(tester, name,
              app: (server) => HomeTestApp(server, brightness: brightness));
          for (final side in ['circles', 'learning']) {
            if (_key('homeSide-$side').evaluate().isNotEmpty) {
              await _tap(tester, 'homeSide-$side');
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
    await _show(tester, 'student-normal', app: _english);
    final journey = tester.getSemantics(find
        .descendant(
            of: _key('homeJourney'), matching: find.byType(MergeSemantics))
        .first);
    expect(journey.flagsCollection.isButton, isTrue);
    expect(journey.label, contains('Your journey'));
    expect(journey.label, contains('Juz Amma complete, 2 more started'));
    expect(journey.label,
        contains("Juz' 1 at 60%, Juz' 29 at 35%, Juz' 30 complete"));

    final revision = tester.getSemantics(find
        .descendant(
            of: _key('homeRevision'), matching: find.byType(MergeSemantics))
        .first);
    expect(
        revision.label,
        contains('Surahs by days since last revision: 14 up to 7, 9 up to 14, '
            '7 up to 21, 5 up to 30, 2 over 30'));
    semantics.dispose();
  });

  testWidgets('dark Home takes its colours from the dark theme',
      (tester) async {
    await _show(tester, 'student-normal',
        app: (server) => HomeTestApp(server, brightness: Brightness.dark));
    final block = tester.widget<Container>(_key('homeSession'));
    expect((block.decoration! as BoxDecoration).color,
        HalaqatyColors.homeSessionDark);
  });
}
