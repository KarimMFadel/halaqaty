import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/attendance/application/attendance_controller.dart';
import 'package:halaqaty_mobile/features/attendance/data/attendance_api_client.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/attendance_screen.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';

import '../../helpers/fake_excuse_server.dart';
import '../../helpers/halaqaty_test_app.dart';
import '../../helpers/small_phone.dart';
import '../../helpers/stub_auth_notifier.dart';

void main() {
  testWidgets('student reads own attendance without correction controls',
      (tester) async {
    final controller = _controller(canCorrect: false);
    await tester.pumpWidget(_app(controller, canCorrect: false));
    await tester.pumpAndSettle();

    expect(find.text('Amina'), findsOneWidget);
    expect(find.text('student-1'), findsNothing);
    expect(find.text('Present'), findsOneWidget);
    expect(find.byKey(const Key('attendanceCorrect-student-1')), findsNothing);
  });

  testWidgets('teacher can open an audited correction dialog', (tester) async {
    final controller = _controller(canCorrect: true);
    await tester.pumpWidget(_app(controller, canCorrect: true));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('attendanceCorrect-student-1')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('attendanceReason')), findsOneWidget);
    expect(find.byKey(const Key('attendanceSaveCorrection')), findsOneWidget);
    expect(
        tester
            .widget<FilledButton>(
              find.byKey(const Key('attendanceSaveCorrection')),
            )
            .onPressed,
        isNull);
    await tester.enterText(
        find.byKey(const Key('attendanceReason')), 'Verified');
    await tester.pump();
    expect(
        tester
            .widget<FilledButton>(
              find.byKey(const Key('attendanceSaveCorrection')),
            )
            .onPressed,
        isNotNull);
  });

  testWidgets('an unknown status is listed, and corrected only to a known one',
      (tester) async {
    final controller = _controller(canCorrect: true, records: [
      {..._recordJson, 'status': 'added_later'},
      {..._recordJson, 'user_id': 'student-2', 'display_name': 'Salem'},
    ]);
    await tester.pumpWidget(_app(controller, canCorrect: true));
    await tester.pumpAndSettle();
    expect(find.text('Unknown'), findsOneWidget);
    expect(find.text('Present'), findsOneWidget);

    await tester.tap(find.byKey(const Key('attendanceCorrect-student-1')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const Key('attendanceReason')), 'Verified');
    await tester.pump();
    final save = find.byKey(const Key('attendanceSaveCorrection'));
    expect(tester.widget<FilledButton>(save).onPressed, isNull);

    await tester.tap(find.byKey(const Key('attendanceStatus')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Late').last);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(save).onPressed, isNotNull);
  });

  testWidgets('attendance screen renders in Arabic RTL', (tester) async {
    final controller = _controller(canCorrect: false);
    await tester.pumpWidget(_app(controller, canCorrect: false, rtl: true));
    await tester.pumpAndSettle();
    expect(find.text('الحضور'), findsOneWidget);
    expect(find.text('حاضر'), findsOneWidget);
  });

  testWidgets('a person without a name is not called Member in Arabic',
      (tester) async {
    final controller = _controller(canCorrect: true, records: [
      {..._recordJson, 'display_name': 'Member'},
    ]);
    await tester.pumpWidget(_app(controller, canCorrect: true, rtl: true));
    await tester.pumpAndSettle();
    expect(find.byTooltip('تصحيح حضور عضو'), findsOneWidget);
    expect(find.textContaining('Member'), findsNothing);
  });

  testWidgets('shows when the session was', (tester) async {
    await tester
        .pumpWidget(_app(_controller(canCorrect: false), canCorrect: false));
    await tester.pumpAndSettle();
    expect(
        find.text('Thursday, December 17, 2026, 7:00\u00A0PM'), findsOneWidget);
  });

  testWidgets('staff cannot correct their own attendance', (tester) async {
    final controller = _controller(canCorrect: true, records: [
      _recordJson,
      {..._recordJson, 'user_id': 'supervisor-1', 'display_name': 'Salem'},
    ]);
    await tester.pumpWidget(
        _app(controller, canCorrect: true, viewerId: 'supervisor-1'));
    await tester.pumpAndSettle();
    expect(find.text('Salem'), findsOneWidget);
    expect(
        find.byKey(const Key('attendanceCorrect-student-1')), findsOneWidget);
    expect(
        find.byKey(const Key('attendanceCorrect-supervisor-1')), findsNothing);
  });

  for (final (reason, arabic, english) in [
    ('excuse_approved', 'قُبل عذر الطالب', 'Excuse accepted'),
    ('excuse_withdrawn', 'لم يعد العذر مقبولًا', 'Excuse no longer accepted'),
    ('Verified', 'تم التصحيح: Verified', 'Corrected: Verified'),
  ]) {
    testWidgets('explains a correction because of $reason', (tester) async {
      for (final rtl in [true, false]) {
        final controller = _controller(canCorrect: false, records: [
          {
            ..._recordJson,
            'correction_id': 'correction-1',
            'correction': {
              'actor_id': 'teacher-1',
              'at': '2026-12-18T10:00:00Z',
              'reason': reason,
              'previous_status': 'absent',
              'new_status': 'excused',
            },
          },
        ]);
        await tester.pumpWidget(KeyedSubtree(
            key: ValueKey(rtl),
            child: _app(controller, canCorrect: false, rtl: rtl)));
        await tester.pumpAndSettle();
        expect(find.text(rtl ? arabic : english), findsOneWidget);
      }
    });
  }

  for (final direction in TextDirection.values) {
    testWidgets(
        'an erased person is a deleted user nobody can correct '
        '(${direction.name}, 200% text)', (tester) async {
      await useSmallPhone(tester);
      final semantics = tester.ensureSemantics();
      final controller = _controller(canCorrect: true, records: [
        _recordJson,
        {
          ..._recordJson,
          'user_id': null,
          'display_name': null,
          'status': 'excused',
          'correction_id': 'correction-1',
          'correction': {
            'actor_id': null,
            'at': '2026-12-18T10:00:00Z',
            'reason': 'excuse_approved',
            'previous_status': 'absent',
            'new_status': 'excused',
          },
        },
      ]);
      await tester.pumpWidget(
          _app(controller, canCorrect: true, builder: largeText(direction)));
      await tester.pumpAndSettle();

      final label =
          direction == TextDirection.rtl ? 'مستخدم محذوف' : 'Deleted user';
      expect(find.text(label), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(label)), findsOneWidget);
      expect(find.byType(IconButton), findsOneWidget,
          reason: 'only Amina can be corrected');
      expect(
          find.byKey(const Key('attendanceCorrect-student-1')), findsOneWidget);
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });
  }

  testWidgets('empty attendance has explicit empty state', (tester) async {
    final controller = _controller(canCorrect: false, records: const []);
    await tester.pumpWidget(_app(controller, canCorrect: false));
    await tester.pumpAndSettle();
    expect(find.text('No attendance records'), findsOneWidget);
  });

  testWidgets('failed attendance load offers retry', (tester) async {
    final controller = _controller(canCorrect: false, fail: true);
    await tester.pumpWidget(_app(controller, canCorrect: false));
    await tester.pumpAndSettle();
    expect(find.text('Unable to load attendance'), findsOneWidget);
    expect(find.byKey(const Key('attendanceRetry')), findsOneWidget);
  });

  for (final direction in TextDirection.values) {
    testWidgets(
        'list and correction dialog fit 320dp at 200% text (${direction.name})',
        (tester) async {
      await useSmallPhone(tester);
      final corrections = <Object?>[];
      final controller =
          _controller(canCorrect: true, corrections: corrections, records: [
        {
          ..._recordJson,
          'display_name': 'عبد الرحمن بن محمد الأنصاري',
          'status': 'excused',
          'correction': {
            'actor_id': 'teacher-1',
            'at': '2026-12-18T10:00:00Z',
            'reason': 'excuse_approved',
            'previous_status': 'absent',
            'new_status': 'excused',
          },
        },
      ]);
      await tester.pumpWidget(
          _app(controller, canCorrect: true, builder: largeText(direction)));
      await tester.pumpAndSettle();

      await tapReachable(
          tester, find.byKey(const Key('attendanceCorrect-student-1')));
      await openKeyboard(tester);
      await tester.enterText(
          find.byKey(const Key('attendanceReason')), 'Arrived\nlate\ntoday');
      await tester.pumpAndSettle();
      await expectReachable(tester, find.byKey(const Key('attendanceStatus')));
      await tapReachable(
          tester, find.byKey(const Key('attendanceSaveCorrection')));
      expect(find.byType(AlertDialog), findsNothing);
      expect(corrections, [
        {
          'status': 'excused',
          'reason': 'Arrived\nlate\ntoday',
        },
      ]);
    });
  }

  testWidgets('the keyboard can close while the correction dialog closes',
      (tester) async {
    await tester.pumpWidget(
        _app(_controller(canCorrect: true), canCorrect: true, rtl: true));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('attendanceCorrect-student-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('attendanceReason')));
    await openKeyboard(tester);
    await tester.tap(find.text('إلغاء'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(AlertDialog), findsNothing);
  });
}

Widget _app(AttendanceController controller,
        {required bool canCorrect,
        bool rtl = false,
        String viewerId = 'teacher-1',
        TransitionBuilder? builder}) =>
    ProviderScope(
      overrides: [
        attendanceControllerProvider((
          sessionId: 'session-1',
          canCorrect: canCorrect,
        )).overrideWith((_) => controller),
        authControllerProvider.overrideWith(
            (_) => StubAuthNotifier(initialState: signedInAs(viewerId))),
      ],
      child: HalaqatyTestApp(
        builder: builder ??
            (_, child) => Directionality(
                textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
                child: child!),
        home: AttendanceScreen(
          sessionId: 'session-1',
          canCorrect: canCorrect,
          startedAt: DateTime.utc(2026, 12, 17, 17),
        ),
      ),
    );

AttendanceController _controller({
  required bool canCorrect,
  List<Map<String, dynamic>>? records,
  List<Object?>? corrections,
  bool fail = false,
}) {
  final dio = Dio(BaseOptions(baseUrl: 'http://localhost'))
    ..interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      if (fail) {
        handler.reject(DioException(
          requestOptions: options,
          response: Response<dynamic>(requestOptions: options, statusCode: 500),
        ));
      } else {
        if (options.method != 'GET') corrections?.add(options.data);
        handler.resolve(Response<List<dynamic>>(
          requestOptions: options,
          statusCode: 200,
          data: options.method == 'GET'
              ? (records ?? [_recordJson])
              : [_recordJson],
        ));
      }
    }));
  return AttendanceController(
    AttendanceApiClient(dio),
    () async => (token: 'token', sessionId: 'auth-session'),
    'session-1',
    canCorrect: canCorrect,
    idempotencyKeyGenerator: () => 'correction-key',
  );
}

final _recordJson = <String, dynamic>{
  'session_id': 'session-1',
  'user_id': 'student-1',
  'display_name': 'Amina',
  'status': 'present',
  'source': 'automatic',
  'first_presence_at': null,
  'correction_id': null,
  'correction': null,
};
