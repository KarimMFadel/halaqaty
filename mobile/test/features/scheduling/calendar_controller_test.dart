import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/scheduling/application/calendar_controller.dart';
import 'package:halaqaty_mobile/features/scheduling/data/calendar_api_client.dart';

void main() {
  test('409 warning result is read from its response object', () {
    final warnings = calendarWarningsFromConflict({
      'error': {
        'warnings': {
          'warnings': [
            {
              'warning_id': 'w-1',
              'first_circle_name': 'Hifz',
              'second_circle_name': 'Tajweed',
              'overlap_starts_at': '2026-10-06T15:00:00Z',
              'overlap_ends_at': '2026-10-06T16:00:00Z',
            }
          ]
        }
      }
    });
    expect(warnings.single.warningId, 'w-1');
  });
  group('CalendarApiClient', () {
    test('requests the selected month with the authenticated session',
        () async {
      RequestOptions? sent;
      final api = CalendarApiClient(_stubDio(
        body: {
          'items': [_itemJson()],
          'warnings': {'warnings': []}
        },
        onRequest: (options) => sent = options,
      ));

      final month = await api.getMonth(
        token: 'firebase-token',
        sessionId: 'backend-session',
        month: DateTime(2026, 10),
      );

      expect(sent?.method, 'GET');
      expect(sent?.path, '/calendar/me');
      expect(sent?.queryParameters['month'], '2026-10');
      expect(sent?.headers['Authorization'], 'Bearer firebase-token');
      expect(sent?.headers['X-Halaqaty-Session-ID'], 'backend-session');
      expect(month.items.single.occurrenceKey, 'sched-1:2026-10-06');
      expect(month.items.single.planningTimezone, 'Africa/Cairo');
    });
  });

  group('CalendarController', () {
    test('Start is allowed from the start minute until the end', () {
      var clock = DateTime.utc(2026, 10, 6, 14, 59, 59);
      final controller = CalendarController(
        CalendarApiClient(Dio()),
        () async => (token: 'token', sessionId: 'session'),
        timezone: 'Africa/Cairo',
        now: () => clock,
      );
      addTearDown(controller.dispose);
      final item = CalendarItem.fromJson({
        ..._itemJson(),
        'schedule_id': 'sched-1',
        'original_local_date': '2026-10-06',
        'viewer_role': 'teacher',
      });
      expect(controller.canStartOccurrence(item), isFalse);
      clock = DateTime.utc(2026, 10, 6, 15);
      expect(controller.canStartOccurrence(item), isTrue);
      clock = item.endsAt.subtract(const Duration(seconds: 1));
      expect(controller.canStartOccurrence(item), isTrue);
      clock = item.endsAt;
      expect(controller.canStartOccurrence(item), isFalse);
    });

    test('a retried occurrence start reuses its key until it succeeds',
        () async {
      final keys = <String>[];
      var fail = true;
      final dio = Dio(BaseOptions(baseUrl: 'http://localhost'));
      dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
        keys.add(options.headers['Idempotency-Key'] as String);
        if (fail) {
          handler.reject(DioException(
              requestOptions: options, type: DioExceptionType.connectionError));
          return;
        }
        handler.resolve(Response<Map<String, dynamic>>(
            requestOptions: options,
            statusCode: 200,
            data: {
              'session': {'id': 'live-1'}
            }));
      }));
      final controller = CalendarController(
        CalendarApiClient(dio),
        () async => (token: 'token', sessionId: 'session'),
        timezone: 'Africa/Cairo',
        now: () => DateTime.utc(2026, 10, 6, 15),
      );
      final item = CalendarItem.fromJson({
        ..._itemJson(),
        'schedule_id': 'sched-1',
        'original_local_date': '2026-10-06',
        'viewer_role': 'teacher',
      });
      expect(controller.canStartOccurrence(item), isTrue);

      final failed = await controller.startOccurrence(item);
      expect(failed, (sessionId: null, failure: CalendarFailure.network));
      expect(controller.state.startingKey, isNull);
      fail = false;
      final started = await controller.startOccurrence(item);
      expect(started, (sessionId: 'live-1', failure: null));
      await controller.startOccurrence(item);

      expect(keys, hasLength(3));
      expect(keys[1], keys[0]);
      expect(keys[2], isNot(keys[0]));
    });

    test('opens the current month in the stored profile timezone', () async {
      final requestedMonths = <String>[];
      final controller = CalendarController(
        CalendarApiClient(_stubDio(
          body: {
            'items': [_itemJson()],
            'warnings': {'warnings': []}
          },
          onRequest: (options) {
            requestedMonths.add(options.queryParameters['month'] as String);
          },
        )),
        () async => (token: 'token', sessionId: 'session'),
        timezone: 'Africa/Cairo',
        now: () => DateTime.utc(2026, 9, 30, 22, 30),
      );
      addTearDown(controller.dispose);

      await controller.load();

      expect(requestedMonths, ['2026-10']);
      expect(controller.state.status, CalendarStatus.ready);
    });

    test('navigates to earlier and later months', () async {
      final requestedMonths = <String>[];
      final controller = CalendarController(
        CalendarApiClient(_stubDio(
          body: {
            'items': [_itemJson()],
            'warnings': {'warnings': []}
          },
          onRequest: (options) {
            requestedMonths.add(options.queryParameters['month'] as String);
          },
        )),
        () async => (token: 'token', sessionId: 'session'),
        timezone: 'UTC',
        now: () => DateTime.utc(2026, 10, 15),
      );
      addTearDown(controller.dispose);

      await controller.load();
      await controller.previousMonth();
      await controller.nextMonth();
      await controller.nextMonth();

      expect(requestedMonths, ['2026-10', '2026-09', '2026-10', '2026-11']);
    });

    test('shows an offline load failure as an error state', () async {
      final controller = CalendarController(
        CalendarApiClient(_stubDio(
          body: {
            'items': [],
            'warnings': {'warnings': []}
          },
          onRequest: (options) => throw DioException(
            requestOptions: options,
            type: DioExceptionType.connectionError,
          ),
        )),
        () async => (token: 'token', sessionId: 'session'),
        timezone: 'UTC',
        now: () => DateTime.utc(2026, 10, 15),
      );
      addTearDown(controller.dispose);

      await controller.load();

      expect(controller.state.status, CalendarStatus.error);
    });

    test('does not show the prior month items under a failed new month',
        () async {
      var requests = 0;
      final controller = CalendarController(
        CalendarApiClient(_stubDio(
          body: {
            'items': [_itemJson()],
            'warnings': {'warnings': []}
          },
          onRequest: (options) {
            requests++;
            if (requests == 2) {
              throw DioException(
                requestOptions: options,
                type: DioExceptionType.connectionError,
              );
            }
          },
        )),
        () async => (token: 'token', sessionId: 'session'),
        timezone: 'UTC',
        now: () => DateTime.utc(2026, 10, 15),
      );
      addTearDown(controller.dispose);

      await controller.load();
      expect(controller.state.items, hasLength(1));
      await controller.nextMonth();

      expect(controller.state.month, DateTime(2026, 11));
      expect(controller.state.status, CalendarStatus.error);
      expect(controller.state.items, isEmpty);
    });
  });
}

Map<String, dynamic> _itemJson({
  String key = 'sched-1:2026-10-06',
  String circleId = 'circle-1',
  String circleName = 'Tajweed Circle',
  String state = 'scheduled',
}) =>
    {
      'occurrence_key': key,
      'session_id': null,
      'circle_id': circleId,
      'circle_name': circleName,
      'title': 'Circle Session',
      'starts_at': '2026-10-06T15:00:00Z',
      'ends_at': '2026-10-06T16:00:00Z',
      'planning_timezone': 'Africa/Cairo',
      'state': state,
    };

Dio _stubDio({
  required Map<String, dynamic> body,
  void Function(RequestOptions)? onRequest,
}) {
  final dio = Dio(BaseOptions(baseUrl: 'http://localhost'));
  dio.interceptors.add(InterceptorsWrapper(
    onRequest: (options, handler) {
      onRequest?.call(options);
      handler.resolve(Response<Map<String, dynamic>>(
        requestOptions: options,
        statusCode: 200,
        data: body,
      ));
    },
  ));
  return dio;
}
