import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/session_card.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_detail_screen.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';
import 'package:halaqaty_mobile/features/scheduling/application/calendar_controller.dart';
import 'package:halaqaty_mobile/features/scheduling/data/calendar_api_client.dart';
import 'package:halaqaty_mobile/features/scheduling/presentation/calendar_screen.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_presence.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_screen.dart';

import '../../helpers/fake_excuse_server.dart';
import '../../helpers/floating_menu.dart';
import '../../helpers/stub_auth_notifier.dart';
import '../../helpers/fake_session_media.dart';
import '../../helpers/fake_session_room.dart';

final _entry = find.byWidgetPredicate((widget) => widget is ExcuseEntry);

void main() {
  // Tall enough to build the sessions below the month grid.
  setUp(() {
    final view = TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .implicitView!;
    view.physicalSize = const Size(2400, 4800);
    addTearDown(view.reset);
  });

  group('month grid', () {
    final october = [
      _item(title: 'Tuesday lesson'),
      _item(key: 'two', title: 'Tuesday review'),
      // 23:30 UTC is already the next day in Cairo.
      _item(
          key: 'late', title: 'Late lesson', startsAt: '2026-10-16T23:30:00Z'),
    ];

    testWidgets('starts on Saturday and marks days in the profile zone',
        (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(_buildScreen(_calendarDio(october)));
      await tester.pumpAndSettle();

      double column(int day) =>
          tester.getCenter(find.byKey(Key('calendarDay-$day'))).dx;
      // October 2026 begins on a Thursday, so Saturday is the third.
      expect(column(3), lessThan(column(4)));
      expect(column(3), lessThan(column(2)));
      expect(tester.getCenter(find.text('Sa')).dx, column(3));

      expect(find.bySemanticsLabel('Saturday'), findsOneWidget);
      expect(find.bySemanticsLabel('October 1, today'), findsOneWidget);
      expect(find.bySemanticsLabel('October 6, 2 sessions'), findsOneWidget);
      expect(find.bySemanticsLabel('October 16'), findsOneWidget);
      expect(find.bySemanticsLabel('October 17, 1 session'), findsOneWidget);
      semantics.dispose();
    });

    for (final (rtl, date) in [
      (false, 'October 17, 2026'),
      (true, '17 أكتوبر 2026'),
    ]) {
      testWidgets('a session writes its month in words, rtl: $rtl',
          (tester) async {
        await tester
            .pumpWidget(_buildScreen(_calendarDio([october.last]), rtl: rtl));
        await tester.pumpAndSettle();
        expect(find.textContaining(date), findsOneWidget);
      });
    }

    testWidgets('one session with unknown values does not hide the month',
        (tester) async {
      await tester.pumpWidget(_buildScreen(_calendarDio([
        _item(title: 'Known lesson'),
        _item(
            key: 'new',
            title: 'New lesson',
            state: 'added_later',
            role: 'added_later',
            sessionId: 's-new',
            excuse: 'added_later'),
      ])));
      await tester.pumpAndSettle();

      expect(find.text('Known lesson'), findsOneWidget);
      expect(find.text('New lesson'), findsOneWidget);
      expect(find.text('Unknown'), findsOneWidget);
      expect(find.byKey(const Key('calendarStart-new')), findsNothing);
    });

    testWidgets('a day filters the list and a second tap clears it',
        (tester) async {
      await tester.pumpWidget(_buildScreen(_calendarDio(october)));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('calendarDay-17')));
      await tester.pumpAndSettle();
      expect(find.text('Sessions on October 17'), findsOneWidget);
      expect(find.text('Late lesson'), findsOneWidget);
      expect(find.text('Tuesday lesson'), findsNothing);

      await tester.tap(find.byKey(const Key('calendarDay-17')));
      await tester.pumpAndSettle();
      expect(find.text('Tuesday lesson'), findsOneWidget);

      await tester.tap(find.byKey(const Key('calendarDay-6')));
      await tester.pumpAndSettle();
      expect(find.text('Late lesson'), findsNothing);
      await tester.tap(find.text('Show whole month'));
      await tester.pumpAndSettle();
      expect(find.text('Late lesson'), findsOneWidget);
    });

    testWidgets('a day without sessions does nothing', (tester) async {
      await tester.pumpWidget(_buildScreen(_calendarDio(october)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('calendarDay-20')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Sessions on'), findsNothing);
      expect(find.text('Late lesson'), findsOneWidget);
    });

    testWidgets('another month starts without a chosen day', (tester) async {
      await tester.pumpWidget(_buildScreen(_calendarDio(october)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('calendarDay-6')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Next month'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Previous month'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Sessions on'), findsNothing);
      expect(find.text('Late lesson'), findsOneWidget);
    });

    testWidgets('large text replaces the grid with a menu of days',
        (tester) async {
      await tester.pumpWidget(
          _buildScreen(_calendarDio(october), rtl: true, textScale: 2));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('calendarGrid')), findsNothing);

      await chooseInMenu(tester, 'اليوم', '17 أكتوبر');
      expect(find.text('جلسات 17 أكتوبر'), findsOneWidget);
      expect(find.text('Late lesson'), findsOneWidget);
      expect(find.text('Tuesday lesson'), findsNothing);

      await chooseInMenu(tester, 'اليوم', 'كل الشهر');
      expect(find.text('Tuesday lesson'), findsOneWidget);
    });

    testWidgets('an empty month explains where sessions come from',
        (tester) async {
      await tester.pumpWidget(_buildScreen(_calendarDio([])));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('calendarGrid')), findsOneWidget);
      expect(find.text('No sessions this month'), findsOneWidget);
      expect(find.textContaining('under Schedule'), findsOneWidget);
      expect(find.byKey(const Key('calendarGoToCircles')), findsOneWidget);
    });
  });

  testWidgets('shows informational overlap details without hiding sessions',
      (tester) async {
    final dio = _calendarDio(
      [_item()],
      warnings: [
        {
          'warning_id': 'w-1',
          'first_circle_name': 'Tajweed Circle',
          'second_circle_name': 'Review Circle',
          'overlap_starts_at': '2026-10-06T15:30:00Z',
          'overlap_ends_at': '2026-10-06T16:00:00Z',
        }
      ],
    );
    await tester.pumpWidget(_buildScreen(dio));
    await tester.pumpAndSettle();

    expect(find.text('Schedule overlap'), findsOneWidget);
    expect(find.textContaining('Tajweed Circle'), findsWidgets);
    expect(find.textContaining('Review Circle'), findsOneWidget);
    expect(find.textContaining('18:30–19:00'), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    expect(find.byKey(const Key('calendarItem-sched-1:2026-10-06')),
        findsOneWidget);
  });

  testWidgets('shows an accessible overlap cue in Arabic RTL', (tester) async {
    final dio = _calendarDio(
      [_item()],
      warnings: [
        {
          'warning_id': 'w-1',
          'first_circle_name': 'حلقة التجويد',
          'second_circle_name': 'حلقة المراجعة',
          'overlap_starts_at': '2026-10-06T15:30:00Z',
          'overlap_ends_at': '2026-10-06T16:00:00Z',
        }
      ],
    );
    await tester.pumpWidget(_buildScreen(dio, rtl: true));
    await tester.pumpAndSettle();

    expect(find.text('تنبيه: تداخل في المواعيد'), findsOneWidget);
    expect(find.textContaining('حلقة التجويد'), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
  });

  testWidgets('shows sessions from multiple circles with accessible identity',
      (tester) async {
    await tester.pumpWidget(_buildScreen(_calendarDio([
      _item(circleId: 'circle-1', circleName: 'Tajweed Circle'),
      _item(
        key: 'sched-2:2026-10-08',
        circleId: 'circle-2',
        circleName: 'Hifz Circle',
      ),
    ])));
    await tester.pumpAndSettle();

    expect(find.text('Tajweed Circle'), findsOneWidget);
    expect(find.text('Hifz Circle'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^Circle: Tajweed Circle')),
        findsOneWidget);
    expect(
        find.bySemanticsLabel(RegExp('^Circle: Hifz Circle')), findsOneWidget);
  });

  testWidgets('labels completed and cancelled sessions distinctly',
      (tester) async {
    await tester.pumpWidget(_buildScreen(_calendarDio([
      _item(state: 'completed', title: 'Completed review'),
      _item(
        key: 'one-off-1',
        state: 'cancelled',
        title: 'Cancelled review',
      ),
    ])));
    await tester.pumpAndSettle();

    expect(find.text('Completed review'), findsOneWidget);
    expect(find.text('Completed'), findsOneWidget);
    expect(find.text('Cancelled review'), findsOneWidget);
    expect(find.text('Cancelled'), findsOneWidget);
  });

  for (final rtl in [false, true]) {
    testWidgets('respects ${rtl ? 'RTL' : 'LTR'} layout direction',
        (tester) async {
      await tester.pumpWidget(_buildScreen(_calendarDio([_item()]), rtl: rtl));
      await tester.pumpAndSettle();

      expect(
        Directionality.of(tester.element(find.byType(CalendarScreen))),
        rtl ? TextDirection.rtl : TextDirection.ltr,
      );
      expect(find.text('Tajweed Circle'), findsOneWidget);
    });
  }

  testWidgets('shows retry after an offline error and recovers',
      (tester) async {
    var requests = 0;
    final dio = _calendarDio([_item()], onRequest: (options, handler) {
      requests++;
      if (requests == 1) {
        handler.reject(DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
        ));
      } else {
        handler.resolve(Response<Map<String, dynamic>>(
          requestOptions: options,
          statusCode: 200,
          data: {
            'items': [_item()],
            'warnings': {'warnings': []}
          },
        ));
      }
    });
    await tester.pumpWidget(_buildScreen(dio));
    await tester.pumpAndSettle();

    expect(find.text('Try again'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    expect(requests, 2);
    expect(find.text('Tajweed Circle'), findsOneWidget);
  });

  for (final rtl in [false, true]) {
    testWidgets(
        'failed refresh retains calendar and offers accurate retry ($rtl)',
        (tester) async {
      var requests = 0;
      final dio = _calendarDio([_item()], onRequest: (options, handler) {
        requests++;
        if (requests == 2) {
          handler.reject(DioException(
            requestOptions: options,
            response:
                Response<dynamic>(requestOptions: options, statusCode: 500),
          ));
        } else {
          handler.resolve(Response<Map<String, dynamic>>(
            requestOptions: options,
            statusCode: 200,
            data: {
              'items': [_item()],
              'warnings': {'warnings': []}
            },
          ));
        }
      });
      await tester.pumpWidget(_buildScreen(dio, rtl: rtl));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
          tester.element(find.byType(CalendarScreen)));
      container.read(calendarControllerProvider.notifier).load();
      await tester.pumpAndSettle();
      expect(find.text('Tajweed Circle'), findsOneWidget);
      expect(
          find.text(rtl
              ? 'تعذر تحديث التقويم — تظهر آخر البيانات المحمّلة'
              : 'Could not refresh — showing last loaded data'),
          findsOneWidget);
      await tester.tap(find.byTooltip(rtl ? 'تحديث' : 'Refresh'));
      await tester.pumpAndSettle();
      expect(requests, 3);
      expect(find.text('Tajweed Circle'), findsOneWidget);
    });
  }

  for (final (state, sessionId, opensRoom) in [
    ('active', 'live-1', true),
    ('scheduled', null, false),
    ('completed', 'ended-1', false),
    ('cancelled', null, false),
  ]) {
    for (final role in ['student', 'supervisor']) {
      testWidgets('a $state card opens its session to a $role', (tester) async {
        await tester.pumpWidget(_buildScreen(_calendarDio(
            [_item(state: state, sessionId: sessionId, role: role)])));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Tajweed Circle'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        if (opensRoom) {
          final room =
              tester.widget<SessionRoomScreen>(find.byType(SessionRoomScreen));
          expect(room.sessionId, sessionId);
          expect(room.canStart, isFalse);
          expect(room.canCorrectAttendance, role == 'supervisor');
          expect(room.circleId, isNotEmpty);
        } else {
          expect(
              tester
                  .widget<CircleDetailScreen>(find.byType(CircleDetailScreen))
                  .circleId,
              'circle-1');
        }
      });
    }
  }

  testWidgets('a live card does not open a second room', (tester) async {
    await tester.pumpWidget(_buildScreen(
        _calendarDio([_item(state: 'active', sessionId: 'live-1')]),
        isInLiveRoom: true));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tajweed Circle'));
    await tester.pumpAndSettle();
    expect(find.byType(SessionRoomScreen), findsNothing);
    expect(find.byKey(const Key('calendarAlreadyInRoom')), findsOneWidget);
  });

  for (final (name, item, label) in [
    ('a planned session', _item(), 'Excuse'),
    ('a live session', _item(state: 'active', sessionId: 's1'), 'Excuse'),
    ('a completed session', _item(state: 'completed'), null),
    ('a cancelled session', _item(state: 'cancelled'), null),
    ('a planned session of staff', _item(role: 'teacher'), null),
    ('a request under review', _item(excuse: 'pending'), 'Under review'),
    (
      'a completed session with a request',
      _item(state: 'completed', excuse: 'approved'),
      'Accepted'
    ),
    ('a refused request', _item(excuse: 'rejected'), 'Not accepted'),
    (
      'a cancelled session with a request',
      _item(state: 'cancelled', excuse: 'pending'),
      'Closed'
    ),
  ]) {
    testWidgets('$name shows ${label ?? 'no excuse entry'}', (tester) async {
      await tester.pumpWidget(_buildScreen(_calendarDio([item])));
      await tester.pumpAndSettle();
      expect(_entry, label == null ? findsNothing : findsOneWidget);
      if (label == null) return;
      expect(find.descendant(of: _entry, matching: find.text(label)),
          findsOneWidget);
      expect(tester.getSize(_entry).height, greaterThanOrEqualTo(48));
    });
  }

  testWidgets('sends an excuse and then shows its status on the card',
      (tester) async {
    final excuses = FakeExcuseServer();
    final dio = _calendarDio(const [], onRequest: (options, handler) {
      final body = options.path.contains('excuse-requests')
          ? excuses.answer(options) as Json
          : {
              'items': [
                _item(excuse: excuses.requests.isEmpty ? null : 'pending')
              ],
              'warnings': {'warnings': <Json>[]},
            };
      handler.resolve(
          Response<Json>(requestOptions: options, statusCode: 200, data: body));
    });
    await tester.pumpWidget(_buildScreen(dio));
    await tester.pumpAndSettle();
    await tester.tap(_entry);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('excuseReason')), 'Ill');
    await tester.pump();
    await tester.tap(find.byKey(const Key('excuseSend')));
    await tester.pumpAndSettle();
    expect(excuses.requests.single['target'],
        {'schedule_id': 'sched-1', 'original_local_date': '2026-10-06'});

    await tester.tap(find.byKey(const Key('progressBack')));
    await tester.pumpAndSettle();
    expect(find.descendant(of: _entry, matching: find.text('Under review')),
        findsOneWidget);
  });

  testWidgets('the excuse action is level with the date and adds no row',
      (tester) async {
    await tester.pumpWidget(_buildScreen(_calendarDio([
      _item(),
      _item(key: 'staff', circleName: 'Other', role: 'teacher'),
    ])));
    await tester.pumpAndSettle();
    double height(String key) =>
        tester.getSize(find.byKey(Key('calendarItem-$key'))).height;
    expect(height('sched-1:2026-10-06'), height('staff'));
    expect(
        tester.getTopLeft(find.text('Excuse')).dy,
        moreOrLessEquals(
            tester.getTopLeft(find.textContaining('18:00').first).dy,
            epsilon: 4));
  });

  for (final rtl in [false, true]) {
    testWidgets('fits 320dp at 200% text, rtl: $rtl', (tester) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_buildScreen(
          _calendarDio([
            _item(),
            _item(key: 'two', excuse: 'pending'),
            _oneOff(),
          ]),
          rtl: rtl,
          textScale: 2));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      if (rtl) expect(find.textContaining('·'), findsNothing);
    });
  }

  group('starting a recurring occurrence (T073)', () {
    // The test clock is the occurrence's start minute, 1 October in Cairo.
    Map<String, dynamic> today(
            {String role = 'teacher', String state = 'scheduled'}) =>
        {
          ..._item(
              key: 'sched-1:2026-10-01',
              role: role,
              state: state,
              startsAt: '2026-10-01T15:00:00Z'),
          'original_local_date': '2026-10-01',
        };
    final start = find.byKey(const Key('calendarStart-sched-1:2026-10-01'));

    Dio startDio(
      List<RequestOptions> starts, {
      int status = 200,
      String code = 'ERR_CONFLICT',
    }) =>
        _calendarDio(const [], onRequest: (options, handler) {
          if (options.method == 'POST') {
            starts.add(options);
            if (status != 200) {
              handler.reject(DioException.badResponse(
                  statusCode: status,
                  requestOptions: options,
                  response: Response<Json>(
                      requestOptions: options,
                      statusCode: status,
                      data: {
                        'error': {'code': code, 'message': code}
                      })));
              return;
            }
            handler.resolve(
                Response<Json>(requestOptions: options, statusCode: 200, data: {
              'session': {'id': 'live-9', 'status': 'active'},
            }));
            return;
          }
          handler.resolve(
              Response<Json>(requestOptions: options, statusCode: 200, data: {
            'items': [today()],
            'warnings': {'warnings': <Json>[]},
          }));
        });

    for (final role in ['teacher', 'supervisor']) {
      for (final rtl in [false, true]) {
        testWidgets('a $role sees Start on today\'s occurrence, rtl: $rtl',
            (tester) async {
          await tester.pumpWidget(
              _buildAtStart(_calendarDio([today(role: role)]), rtl: rtl));
          await tester.pumpAndSettle();
          expect(
              find.descendant(
                  of: start,
                  matching: find.text(rtl ? 'بدء الجلسة' : 'Start session')),
              findsOneWidget);
          expect(tester.getSize(start).height, greaterThanOrEqualTo(48));
        });
      }
    }

    for (final (name, item) in [
      ('a student', today(role: 'student')),
      ('a live session', today(state: 'active')),
      ('a completed session', today(state: 'completed')),
      ('a cancelled session', today(state: 'cancelled')),
      ('a later day', _item(role: 'teacher')),
      ('a one-off session on a later day', _oneOff()),
    ]) {
      testWidgets('$name has no Start', (tester) async {
        await tester.pumpWidget(_buildAtStart(_calendarDio([item])));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('calendarItems')), findsOneWidget);
        expect(find.text('Start session'), findsNothing);
      });
    }

    testWidgets('Start sends the occurrence start and enters its room',
        (tester) async {
      final starts = <RequestOptions>[];
      await tester.pumpWidget(_buildAtStart(startDio(starts)));
      await tester.pumpAndSettle();

      await tester.tap(start);
      await tester.pumpAndSettle();

      expect(starts.single.path,
          '/circles/circle-1/schedules/sched-1/occurrences/2026-10-01/start');
      expect(starts.single.headers['Idempotency-Key'], isNotEmpty);
      final room =
          tester.widget<SessionRoomScreen>(find.byType(SessionRoomScreen));
      expect(room.sessionId, 'live-9');
      expect(room.canStart, isTrue);
      final container = ProviderScope.containerOf(
          tester.element(find.byType(SessionRoomScreen)));
      expect(container.read(sessionRoomControllerProvider('live-9')).status,
          SessionRoomStatus.connected);
    });

    for (final rtl in [false, true]) {
      testWidgets('a refused start says so and opens no room, rtl: $rtl',
          (tester) async {
        final starts = <RequestOptions>[];
        await tester
            .pumpWidget(_buildAtStart(startDio(starts, status: 409), rtl: rtl));
        await tester.pumpAndSettle();

        await tester.tap(start);
        await tester.pumpAndSettle();

        expect(starts, hasLength(1));
        expect(find.byType(SessionRoomScreen), findsNothing);
        expect(
            find.text(rtl
                ? 'لا يمكن بدء هذه الجلسة الآن. ربما أُلغيت أو انتهت.'
                : 'This session can no longer be started. It may have been cancelled or ended.'),
            findsOneWidget);
      });
    }

    testWidgets('Start does not open a second room', (tester) async {
      final starts = <RequestOptions>[];
      await tester
          .pumpWidget(_buildAtStart(startDio(starts), isInLiveRoom: true));
      await tester.pumpAndSettle();
      await tester.tap(start);
      await tester.pumpAndSettle();
      expect(starts, isEmpty);
      expect(find.byType(SessionRoomScreen), findsNothing);
      expect(find.byKey(const Key('calendarAlreadyInRoom')), findsOneWidget);
    });
  });

  group('Start shows from the start minute (Karim, 2026-12-23)', () {
    // 15:00 to 16:00 UTC, 18:00 to 19:00 in Cairo.
    final item = {
      ..._item(
          key: 'sched-1:2026-10-01',
          role: 'teacher',
          startsAt: '2026-10-01T15:00:00Z'),
      'original_local_date': '2026-10-01',
    };
    final start = find.byKey(const Key('calendarStart-sched-1:2026-10-01'));

    for (final rtl in [false, true]) {
      testWidgets('Start appears by itself at the start minute, rtl: $rtl',
          (tester) async {
        var clock = DateTime.utc(2026, 10, 1, 14, 59, 30);
        var loads = 0;
        await tester.pumpWidget(_buildScreen(
            _calendarDio([item], onRequest: (options, handler) {
              loads++;
              handler.resolve(Response<Json>(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'items': [item],
                    'warnings': {'warnings': <Json>[]},
                  }));
            }),
            rtl: rtl,
            now: () => clock));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('calendarItem-sched-1:2026-10-01')),
            findsOneWidget);
        expect(start, findsNothing);

        clock = DateTime.utc(2026, 10, 1, 14, 59, 59);
        await tester.pump(const Duration(seconds: 29));
        expect(start, findsNothing);

        clock = DateTime.utc(2026, 10, 1, 15);
        await tester.pump(const Duration(seconds: 1));
        expect(
            find.descendant(
                of: start,
                matching: find.text(rtl ? 'بدء الجلسة' : 'Start session')),
            findsOneWidget);
        expect(loads, 1, reason: 'no refresh is needed');
      });
    }

    testWidgets('Start shows until the end and goes away after it',
        (tester) async {
      var clock = DateTime.utc(2026, 10, 1, 15, 59, 59);
      await tester
          .pumpWidget(_buildScreen(_calendarDio([item]), now: () => clock));
      await tester.pumpAndSettle();
      expect(start, findsOneWidget);

      clock = DateTime.utc(2026, 10, 1, 16);
      await tester.pump(const Duration(seconds: 1));
      expect(start, findsNothing);
      expect(find.byKey(const Key('calendarItem-sched-1:2026-10-01')),
          findsOneWidget);
    });

    testWidgets('a session that already ended shows no Start', (tester) async {
      await tester.pumpWidget(_buildScreen(_calendarDio([item]),
          now: () => DateTime.utc(2026, 10, 1, 17)));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('calendarItems')), findsOneWidget);
      expect(start, findsNothing);
    });

    for (final rtl in [false, true]) {
      testWidgets('a start the server finds too early says so, rtl: $rtl',
          (tester) async {
        final starts = <RequestOptions>[];
        await tester.pumpWidget(_buildScreen(
            _calendarDio(const [], onRequest: (options, handler) {
              if (options.method == 'POST') {
                starts.add(options);
                handler.reject(DioException.badResponse(
                    statusCode: 409,
                    requestOptions: options,
                    response: Response<Json>(
                        requestOptions: options,
                        statusCode: 409,
                        data: {
                          'error': {
                            'code': 'ERR_SESSION_TOO_EARLY',
                            'message': 'too early'
                          }
                        })));
                return;
              }
              handler.resolve(Response<Json>(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'items': [item],
                    'warnings': {'warnings': <Json>[]},
                  }));
            }),
            rtl: rtl,
            now: () => DateTime.utc(2026, 10, 1, 15)));
        await tester.pumpAndSettle();

        await tester.tap(start);
        await tester.pumpAndSettle();

        expect(starts, hasLength(1));
        expect(find.byType(SessionRoomScreen), findsNothing);
        expect(
            find.text(rtl
                ? 'لم يحن موعد هذه الجلسة بعد. ابدأها عند وقتها.'
                : 'This session has not reached its start time yet. Start it when it is due.'),
            findsOneWidget);
      });
    }
  });

  group('starting a one-off session', () {
    // 15:00 to 16:30 UTC on 6 October.
    final start = find.byKey(const Key('calendarStart-one-1'));
    DateTime due() => DateTime.utc(2026, 10, 6, 15);

    for (final rtl in [false, true]) {
      testWidgets(
          'Start appears by itself beside edit and cancel at 320dp and 200% text, rtl: $rtl',
          (tester) async {
        tester.view.physicalSize = const Size(320, 1600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        var clock = DateTime.utc(2026, 10, 6, 14, 59, 59);
        await tester.pumpWidget(_buildScreen(_calendarDio([_oneOff()]),
            rtl: rtl, textScale: 2, now: () => clock));
        await tester.pumpAndSettle();
        expect(start, findsNothing);

        clock = due();
        await tester.pump(const Duration(seconds: 1));
        expect(
            find.descendant(
                of: start,
                matching: find.text(rtl ? 'بدء الجلسة' : 'Start session')),
            findsOneWidget);
        expect(find.byKey(const Key('oneOffEdit-one-1')), findsOneWidget);
        expect(find.byKey(const Key('oneOffCancel-one-1')), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    for (final (name, item) in [
      ('a student', _oneOff(role: 'student')),
      ('a live session', _oneOff(state: 'active')),
      ('a cancelled session', _oneOff(state: 'cancelled')),
    ]) {
      testWidgets('$name has no Start', (tester) async {
        await tester.pumpWidget(_buildScreen(_calendarDio([item]), now: due));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('calendarItem-one-1')), findsOneWidget);
        expect(start, findsNothing);
      });
    }

    for (final (name, code) in [
      ('enters its room', null),
      ('says that it is too early', 'ERR_SESSION_TOO_EARLY'),
      ('says that it can no longer start', 'ERR_CONFLICT'),
    ]) {
      testWidgets('Start sends the session start and $name', (tester) async {
        final posts = <String>[];
        await tester.pumpWidget(_buildScreen(
            _calendarDio(const [], onRequest: (options, handler) {
              if (options.method == 'POST') posts.add(options.path);
              if (options.method == 'POST' && code != null) {
                handler.reject(DioException.badResponse(
                    statusCode: 409,
                    requestOptions: options,
                    response: Response<Json>(
                        requestOptions: options,
                        statusCode: 409,
                        data: {
                          'error': {'code': code, 'message': code}
                        })));
                return;
              }
              handler.resolve(Response<Json>(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'items': [_oneOff()],
                    'warnings': {'warnings': <Json>[]},
                  }));
            }),
            now: due));
        await tester.pumpAndSettle();

        await tester.tap(start);
        await tester.pumpAndSettle();

        expect(posts, ['/sessions/one-1/start']);
        final room = find.byType(SessionRoomScreen);
        if (code == null) {
          expect(tester.widget<SessionRoomScreen>(room).sessionId, 'one-1');
          return;
        }
        expect(room, findsNothing);
        expect(
            find.textContaining(code == 'ERR_CONFLICT'
                ? 'can no longer be started'
                : 'has not reached its start time'),
            findsOneWidget);
      });
    }
  });

  group('one-off session actions', () {
    final edit = find.byKey(const Key('oneOffEdit-one-1'));
    final cancel = find.byKey(const Key('oneOffCancel-one-1'));

    for (final role in ['teacher', 'supervisor']) {
      for (final rtl in [false, true]) {
        testWidgets('a $role sees edit and cancel, rtl: $rtl', (tester) async {
          await tester.pumpWidget(
              _buildScreen(_calendarDio([_oneOff(role: role)]), rtl: rtl));
          await tester.pumpAndSettle();
          expect(
              find.descendant(
                  of: edit, matching: find.text(rtl ? 'تعديل' : 'Edit')),
              findsOneWidget);
          expect(
              find.descendant(
                  of: cancel,
                  matching: find.text(rtl ? 'إلغاء الجلسة' : 'Cancel session')),
              findsOneWidget);
          expect(tester.getSize(edit).height, greaterThanOrEqualTo(48));
          expect(tester.getSize(cancel).height, greaterThanOrEqualTo(48));
        });
      }
    }

    for (final (name, item) in [
      ('a student', _oneOff(role: 'student')),
      ('a started session', _oneOff(state: 'active')),
      ('an ended session', _oneOff(state: 'completed')),
      ('a cancelled session', _oneOff(state: 'cancelled')),
      ('a recurring occurrence', _item(role: 'teacher', sessionId: 'one-1')),
    ]) {
      testWidgets('$name has no edit or cancel', (tester) async {
        await tester.pumpWidget(_buildScreen(_calendarDio([item])));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('calendarItems')), findsOneWidget);
        expect(find.textContaining('Edit'), findsNothing);
        expect(find.text('Cancel session'), findsNothing);
      });
    }

    testWidgets('cancelling asks first, then patches and reloads',
        (tester) async {
      final patches = <RequestOptions>[];
      var cancelled = false;
      final dio = _calendarDio(const [], onRequest: (options, handler) {
        if (options.method == 'PATCH') {
          patches.add(options);
          cancelled = true;
          handler.resolve(Response<Json>(
              requestOptions: options,
              statusCode: 200,
              data: _oneOff(state: 'cancelled')));
          return;
        }
        handler.resolve(
            Response<Json>(requestOptions: options, statusCode: 200, data: {
          'items': [_oneOff(state: cancelled ? 'cancelled' : 'scheduled')],
          'warnings': {'warnings': <Json>[]},
        }));
      });
      await tester.pumpWidget(_buildScreen(dio, rtl: true));
      await tester.pumpAndSettle();

      await tester.tap(cancel);
      await tester.pumpAndSettle();
      await tester.tap(find.text('إبقاء الجلسة'));
      await tester.pumpAndSettle();
      expect(patches, isEmpty);

      await tester.tap(cancel);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('oneOffCancelConfirm')));
      await tester.pumpAndSettle();
      expect(patches.single.path, '/sessions/one-1/planned-details');
      expect(patches.single.data, {
        'expected_version': 2,
        'cancelled': true,
        'confirm_overlaps': false
      });
      expect(patches.single.headers['Idempotency-Key'], isNotEmpty);
      expect(find.text('ملغاة'), findsOneWidget);
      expect(cancel, findsNothing);
    });

    testWidgets('a failed cancel says so and keeps the session',
        (tester) async {
      final dio = _calendarDio(const [], onRequest: (options, handler) {
        if (options.method == 'PATCH') {
          handler.reject(DioException(
              requestOptions: options,
              response:
                  Response<Json>(requestOptions: options, statusCode: 409)));
          return;
        }
        handler.resolve(
            Response<Json>(requestOptions: options, statusCode: 200, data: {
          'items': [_oneOff()],
          'warnings': {'warnings': <Json>[]},
        }));
      });
      await tester.pumpWidget(_buildScreen(dio));
      await tester.pumpAndSettle();
      await tester.tap(cancel);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('oneOffCancelConfirm')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('oneOffChangeFailed')), findsOneWidget);
      expect(cancel, findsOneWidget);
    });

    testWidgets('editing opens the plan filled in and patches the change',
        (tester) async {
      final patches = <RequestOptions>[];
      final dio = _calendarDio(const [], onRequest: (options, handler) {
        if (options.method == 'PATCH') {
          patches.add(options);
          handler.resolve(Response<Json>(
              requestOptions: options,
              statusCode: 200,
              data: _oneOff(title: 'Moved lesson')));
          return;
        }
        handler.resolve(
            Response<Json>(requestOptions: options, statusCode: 200, data: {
          'items': [
            _oneOff(title: patches.isEmpty ? 'One lesson' : 'Moved lesson')
          ],
          'warnings': {'warnings': <Json>[]},
        }));
      });
      await tester.pumpWidget(_buildScreen(dio));
      await tester.pumpAndSettle();
      await tester.tap(edit);
      await tester.pumpAndSettle();

      String field(String key) =>
          tester.widget<TextFormField>(find.byKey(Key(key))).controller!.text;
      expect(find.text('Edit session'), findsOneWidget);
      expect(field('oneOffDate'), '2026-10-06');
      expect(find.text('18:00'), findsOneWidget);
      expect(menuValue(tester, 'Duration'), '1.5 hours');
      expect(find.text('Ends at 19:30'), findsOneWidget);
      expect(field('oneOffTitle'), 'One lesson');

      await tester.enterText(
          find.byKey(const Key('oneOffTitle')), 'Moved lesson');
      await chooseInMenu(tester, 'Duration', '2 hours');
      await tester.tap(find.byKey(const Key('oneOffSave')));
      await tester.pumpAndSettle();

      expect(patches.single.path, '/sessions/one-1/planned-details');
      expect(patches.single.data, {
        'expected_version': 2,
        'plan': {
          'mode': 'one_off',
          'title': 'Moved lesson',
          'anchor_local_date': '2026-10-06',
          'local_start_time': '18:00',
          'local_end_time': '20:00',
          'duration_minutes': 120,
          'timezone': 'Africa/Cairo',
        },
        'confirm_overlaps': false,
        'confirmed_warning_ids': <String>[],
      });
      expect(find.text('Moved lesson'), findsOneWidget);
      expect(find.text('Edit session'), findsNothing);
    });
  });

  testWidgets('navigates to earlier and later months', (tester) async {
    final requestedMonths = <String>[];
    final dio = _calendarDio([_item()], onRequest: (options, handler) {
      requestedMonths.add(options.queryParameters['month'] as String);
      handler.resolve(Response<Map<String, dynamic>>(
        requestOptions: options,
        statusCode: 200,
        data: {
          'items': [_item()],
          'warnings': {'warnings': []}
        },
      ));
    });
    await tester.pumpWidget(_buildScreen(dio));
    await tester.pumpAndSettle();

    expect(find.text('October 2026'), findsOneWidget);
    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Next month'));
    await tester.pumpAndSettle();

    expect(requestedMonths, ['2026-10', '2026-09', '2026-10']);
  });
}

/// The calendar at an occurrence's start minute, 15:00 UTC on 1 October.
Widget _buildAtStart(
  Dio dio, {
  bool rtl = false,
  bool isInLiveRoom = false,
}) =>
    _buildScreen(dio,
        rtl: rtl,
        isInLiveRoom: isInLiveRoom,
        now: () => DateTime.utc(2026, 10, 1, 15));

Widget _buildScreen(
  Dio dio, {
  bool rtl = false,
  bool isInLiveRoom = false,
  double textScale = 1,
  DateTime Function()? now,
}) =>
    ProviderScope(
      overrides: [
        dioProvider.overrideWithValue(dio),
        authControllerProvider.overrideWith(
            (_) => StubAuthNotifier(initialState: signedInAs('student-1'))),
        progressCredentialsProvider.overrideWithValue(
            () async => (token: 'token', sessionId: 'session-1')),
        isInLiveRoomProvider.overrideWithValue(() => isInLiveRoom),
        circleDetailProvider
            .overrideWith((_, __) => Completer<CircleResponse>().future),
        circleMembersProvider
            .overrideWith((_, __) => Completer<List<CircleMember>>().future),
        sessionRoomControllerProvider.overrideWith((_, __) =>
            fakeRoomController(
                api: FakeRoomApi(),
                media: FakeMicrophoneMedia(),
                permission: FakeMicrophonePermission(),
                realtime: FakeRoomRealtime())),
        calendarApiClientProvider.overrideWithValue(CalendarApiClient(dio)),
        calendarControllerProvider.overrideWith((ref) => CalendarController(
              ref.watch(calendarApiClientProvider),
              () async => (token: 'firebase-token', sessionId: 'session-1'),
              timezone: 'Africa/Cairo',
              now: now ?? () => DateTime.utc(2026, 9, 30, 22, 30),
            )),
        oneOffControllerProvider
            .overrideWith((ref, circleId) => OneOffController(
                  ref.watch(calendarApiClientProvider),
                  () async => (token: 'firebase-token', sessionId: 'session-1'),
                  circleId,
                )),
      ],
      child: MaterialApp(
        theme: halaqatyLightTheme(),
        home: const CalendarScreen(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: Directionality(
            textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
            child: child!,
          ),
        ),
      ),
    );

Dio _calendarDio(
  List<Map<String, dynamic>> items, {
  List<Map<String, dynamic>> warnings = const [],
  void Function(RequestOptions, RequestInterceptorHandler)? onRequest,
}) {
  final dio = Dio(BaseOptions(baseUrl: 'http://localhost'));
  dio.interceptors.add(InterceptorsWrapper(
    onRequest: (options, handler) {
      if (onRequest != null) {
        onRequest(options, handler);
      } else {
        handler.resolve(Response<Map<String, dynamic>>(
          requestOptions: options,
          statusCode: 200,
          data: {
            'items': items,
            'warnings': {'warnings': warnings}
          },
        ));
      }
    },
  ));
  return dio;
}

Map<String, dynamic> _item({
  String key = 'sched-1:2026-10-06',
  String circleId = 'circle-1',
  String circleName = 'Tajweed Circle',
  String title = 'Circle Session',
  String state = 'scheduled',
  String? sessionId,
  String role = 'student',
  String? excuse,
  String startsAt = '2026-10-06T15:00:00Z',
}) =>
    {
      'occurrence_key': key,
      'session_id': sessionId,
      'viewer_role': role,
      'schedule_id': 'sched-1',
      'original_local_date': '2026-10-06',
      'excuse_request': excuse == null ? null : {'id': 'r1', 'status': excuse},
      'circle_id': circleId,
      'circle_name': circleName,
      'title': title,
      'starts_at': startsAt,
      'ends_at': DateTime.parse(startsAt)
          .add(const Duration(hours: 1))
          .toIso8601String(),
      'planning_timezone': 'Africa/Cairo',
      'state': state,
    };

Map<String, dynamic> _oneOff({
  String state = 'scheduled',
  String role = 'teacher',
  String title = 'One lesson',
}) =>
    {
      ..._item(
          key: 'one-1',
          title: title,
          state: state,
          sessionId: 'one-1',
          role: role),
      'schedule_id': null,
      'original_local_date': null,
      'version': 2,
      'ends_at': '2026-10-06T16:30:00Z',
    };
