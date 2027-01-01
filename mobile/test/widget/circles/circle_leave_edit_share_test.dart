import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_detail_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_retirement_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/edit_circle_screen.dart';

const _link = 'https://halaqaty.app/join/HLQ-7X2K';

class _FakeCircleApi extends CircleApiClient {
  _FakeCircleApi({this.leaveErrorCode, this.updateFieldErrors}) : super(Dio());

  final String? leaveErrorCode;
  final Map<String, String>? updateFieldErrors;
  final leaves = <String>[];
  final updates = <Map<String, dynamic>>[];

  @override
  Future<void> leaveCircle({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
  }) async {
    leaves.add(circleId);
    if (leaveErrorCode != null) {
      throw DioException(
        requestOptions: RequestOptions(path: '/circles/$circleId/leave'),
        response: Response(
          requestOptions: RequestOptions(path: '/circles/$circleId/leave'),
          statusCode: 409,
          data: {
            'error': {'code': leaveErrorCode, 'message': 'conflict'},
          },
        ),
      );
    }
  }

  @override
  Future<CircleResponse> updateCircle({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
    required UpdateCircleRequest request,
  }) async {
    updates.add(request.toJson());
    if (updateFieldErrors != null) {
      throw DioException(
        requestOptions: RequestOptions(path: '/circles/$circleId'),
        response: Response(
          requestOptions: RequestOptions(path: '/circles/$circleId'),
          statusCode: 400,
          data: {
            'error': {
              'code': 'ERR_VALIDATION_FAILED',
              'message': 'validation failed',
              'fields': updateFieldErrors,
            },
          },
        ),
      );
    }
    return _circle(name: request.name);
  }
}

CircleResponse _circle({
  String name = 'حلقة النور',
  bool isArchived = false,
  int maxCapacity = 30,
  String joinPolicy = 'open',
}) =>
    CircleResponse(
      id: 'circle-1',
      name: name,
      inviteCode: 'HLQ-7X2K',
      inviteLink: _link,
      description: 'وصف',
      rules: 'قواعد',
      maxCapacity: maxCapacity,
      createdAt: DateTime.utc(2026, 8, 1),
      isArchived: isArchived,
      joinPolicy: joinPolicy,
    );

Widget _app({
  required CircleRole role,
  bool isArchived = false,
  String joinPolicy = 'open',
  _FakeCircleApi? api,
  TextDirection direction = TextDirection.rtl,
}) =>
    ProviderScope(
      overrides: [
        circleCredentialsProvider.overrideWith(
          (_) => () => Future.value((token: 'token', sessionId: 'session')),
        ),
        circleApiClientProvider.overrideWithValue(api ?? _FakeCircleApi()),
        circleDetailProvider('circle-1').overrideWith(
          (_) => Future.value(
              _circle(isArchived: isArchived, joinPolicy: joinPolicy)),
        ),
        circleMembersProvider('circle-1').overrideWith(
          (_) => Future.value([
            CircleMember(
              userId: 'me',
              displayName: 'مريم',
              role: role,
              joinedAt: DateTime.utc(2026, 8, 1),
            ),
          ]),
        ),
      ],
      child: MaterialApp(
        builder: (_, child) =>
            Directionality(textDirection: direction, child: child!),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                key: const Key('openDetail'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const CircleDetailScreen(
                      circleId: 'circle-1',
                      currentUserId: 'me',
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );

Future<void> _openDetail(WidgetTester tester, Widget app) async {
  tester.view.physicalSize = const Size(900, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(app);
  await tester.tap(find.byKey(const Key('openDetail')));
  await tester.pumpAndSettle();
}

Future<void> _tapTile(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

void main() {
  group('share circle link (T097)', () {
    for (final role in CircleRole.values) {
      testWidgets('every ${role.name} can copy the circle link',
          (tester) async {
        String? copied;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              copied = (call.arguments as Map)['text'] as String?;
            }
            return null;
          },
        );
        addTearDown(() => tester.binding.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null));

        await _openDetail(tester, _app(role: role));
        await _tapTile(tester, 'shareCircleLink');

        expect(copied, _link);
        expect(find.text('تم نسخ رابط الحلقة'), findsOneWidget);
      });
    }

    testWidgets('the link is not offered in an archived circle',
        (tester) async {
      await _openDetail(
          tester, _app(role: CircleRole.student, isArchived: true));
      expect(find.byKey(const Key('shareCircleLink')), findsNothing);
    });
  });

  group('edit circle (T096)', () {
    testWidgets('only a teacher sees the edit entry', (tester) async {
      for (final role in CircleRole.values) {
        await tester.pumpWidget(const SizedBox());
        await _openDetail(tester, _app(role: role));
        expect(
          find.byKey(const Key('openCircleEdit')),
          role == CircleRole.teacher ? findsOneWidget : findsNothing,
          reason: role.name,
        );
      }
    });

    testWidgets('a teacher saves changed details and returns', (tester) async {
      final api = _FakeCircleApi();
      await _openDetail(tester, _app(role: CircleRole.teacher, api: api));
      await _tapTile(tester, 'openCircleEdit');
      expect(find.byType(EditCircleScreen), findsOneWidget);
      expect(find.text('حلقة النور'), findsOneWidget);

      await tester.enterText(
          find.byKey(const Key('editCircleNameField')), 'حلقة الفجر');
      await tester.enterText(
          find.byKey(const Key('editCircleDescriptionField')), '');
      await tester.enterText(
          find.byKey(const Key('editCircleCapacityField')), '20');
      await tester.ensureVisible(find.byKey(const Key('editCircleSaveButton')));
      await tester.tap(find.byKey(const Key('editCircleSaveButton')));
      await tester.pumpAndSettle();

      expect(api.updates, hasLength(1));
      expect(api.updates.single['name'], 'حلقة الفجر');
      expect(api.updates.single['max_capacity'], 20);
      expect(api.updates.single.containsKey('description'), isTrue);
      expect(api.updates.single['description'], isNull);
      expect(api.updates.single['join_policy'], 'open',
          reason: 'saving other details keeps the join policy');
      expect(find.byType(EditCircleScreen), findsNothing);
    });

    testWidgets('a teacher turns on join approval (ADR-039)', (tester) async {
      final api = _FakeCircleApi();
      await _openDetail(tester, _app(role: CircleRole.teacher, api: api));
      await _tapTile(tester, 'openCircleEdit');
      await _tapTile(tester, 'editCircleJoinApprovalField');
      await tester.ensureVisible(find.byKey(const Key('editCircleSaveButton')));
      await tester.tap(find.byKey(const Key('editCircleSaveButton')));
      await tester.pumpAndSettle();

      expect(api.updates.single['join_policy'], 'approval');
    });

    testWidgets('teachers and supervisors see the join requests entry',
        (tester) async {
      for (final role in CircleRole.values) {
        await tester.pumpWidget(const SizedBox());
        await _openDetail(tester, _app(role: role));
        expect(
          find.byKey(const Key('openJoinRequests')),
          role.isStaff ? findsOneWidget : findsNothing,
          reason: role.name,
        );
      }
      await tester.pumpWidget(const SizedBox());
      await _openDetail(
          tester, _app(role: CircleRole.teacher, isArchived: true));
      expect(find.byKey(const Key('openJoinRequests')), findsNothing);
    });

    testWidgets('an unknown way to join is not called open', (tester) async {
      await _openDetail(
          tester, _app(role: CircleRole.teacher, joinPolicy: 'added_later'));
      expect(
          find.descendant(
              of: find.byKey(const Key('openJoinRequests')),
              matching: find.text('غير معروف')),
          findsOneWidget);
      expect(find.text('الانضمام مفتوح'), findsNothing);
    });

    testWidgets(
        'choices this version does not know stay as they are when saved',
        (tester) async {
      final api = _FakeCircleApi();
      await tester.pumpWidget(ProviderScope(
        overrides: [
          circleCredentialsProvider.overrideWith(
              (_) => () async => (token: 'token', sessionId: 'session')),
          circleApiClientProvider.overrideWithValue(api),
        ],
        child: MaterialApp(
          home: EditCircleScreen(
            circle: CircleResponse(
              id: 'circle-1',
              name: 'Fajr',
              inviteCode: 'CODE',
              inviteLink: 'https://example.test/CODE',
              createdAt: DateTime.utc(2026),
              genderRestriction: 'added_later',
              language: 'xx',
              joinPolicy: 'added_later',
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Unknown'), findsNWidgets(2));

      await tester.ensureVisible(find.byKey(const Key('editCircleSaveButton')));
      await tester.tap(find.byKey(const Key('editCircleSaveButton')));
      await tester.pumpAndSettle();
      final sent = api.updates.single;
      expect(sent['gender_restriction'], 'added_later');
      expect(sent['language'], 'xx');
      expect(sent['join_policy'], 'added_later');
    });

    testWidgets('capacity above 30 is refused before sending', (tester) async {
      final api = _FakeCircleApi();
      await _openDetail(tester, _app(role: CircleRole.teacher, api: api));
      await _tapTile(tester, 'openCircleEdit');

      await tester.enterText(
          find.byKey(const Key('editCircleCapacityField')), '31');
      await tester.ensureVisible(find.byKey(const Key('editCircleSaveButton')));
      await tester.tap(find.byKey(const Key('editCircleSaveButton')));
      await tester.pumpAndSettle();

      expect(api.updates, isEmpty);
      expect(find.text('السعة بين 2 و30'), findsOneWidget);
    });

    testWidgets('server field errors stay on the form', (tester) async {
      final api = _FakeCircleApi(
          updateFieldErrors: {'name': 'name must be between 2 and 100'});
      await _openDetail(tester, _app(role: CircleRole.teacher, api: api));
      await _tapTile(tester, 'openCircleEdit');
      await tester.ensureVisible(find.byKey(const Key('editCircleSaveButton')));
      await tester.tap(find.byKey(const Key('editCircleSaveButton')));
      await tester.pumpAndSettle();

      expect(find.byType(EditCircleScreen), findsOneWidget);
      expect(find.text('اسم الحلقة من حرفين إلى 100 حرف.'), findsOneWidget);
    });

    testWidgets('the edit screen reads in English', (tester) async {
      await _openDetail(
        tester,
        _app(role: CircleRole.teacher, direction: TextDirection.ltr),
      );
      await _tapTile(tester, 'openCircleEdit');
      expect(find.text('Edit circle'), findsOneWidget);
      expect(find.text('Save changes'), findsOneWidget);
      expect(find.text('Maximum capacity (2–30)'), findsOneWidget);
    });
  });

  group('leave circle (T095)', () {
    testWidgets('a student confirms, leaves and returns', (tester) async {
      final api = _FakeCircleApi();
      await _openDetail(tester, _app(role: CircleRole.student, api: api));
      await _tapTile(tester, 'leaveCircle');
      expect(find.byKey(const Key('confirmLeaveCircle')), findsOneWidget);

      await tester.tap(find.byKey(const Key('confirmLeaveCircle')));
      await tester.pumpAndSettle();

      expect(api.leaves, ['circle-1']);
      expect(find.byType(CircleDetailScreen), findsNothing);
    });

    testWidgets('cancelling keeps the membership', (tester) async {
      final api = _FakeCircleApi();
      await _openDetail(tester, _app(role: CircleRole.supervisor, api: api));
      await _tapTile(tester, 'leaveCircle');
      await tester.tap(find.text('إلغاء'));
      await tester.pumpAndSettle();

      expect(api.leaves, isEmpty);
      expect(find.byType(CircleDetailScreen), findsOneWidget);
    });

    testWidgets('the last teacher is offered to archive instead',
        (tester) async {
      final api = _FakeCircleApi(leaveErrorCode: 'ERR_CIRCLE_LAST_TEACHER');
      await _openDetail(tester, _app(role: CircleRole.teacher, api: api));
      await _tapTile(tester, 'leaveCircle');
      await tester.tap(find.byKey(const Key('confirmLeaveCircle')));
      await tester.pumpAndSettle();

      expect(find.byType(CircleDetailScreen), findsOneWidget);
      expect(find.byKey(const Key('leaveLastTeacherDialog')), findsOneWidget);
      await tester.tap(find.byKey(const Key('leaveOpenArchive')));
      await tester.pumpAndSettle();
      expect(find.byType(CircleRetirementScreen), findsOneWidget);
    });

    testWidgets('the owner is told to transfer or archive first',
        (tester) async {
      final api = _FakeCircleApi(leaveErrorCode: 'ERR_CIRCLE_OWNER_LEAVE');
      await _openDetail(tester, _app(role: CircleRole.teacher, api: api));
      await _tapTile(tester, 'leaveCircle');
      await tester.tap(find.byKey(const Key('confirmLeaveCircle')));
      await tester.pumpAndSettle();

      expect(find.byType(CircleDetailScreen), findsOneWidget);
      expect(find.byKey(const Key('leaveOwnerDialog')), findsOneWidget);
      expect(find.text('أنت مالك الحلقة'), findsOneWidget);
      await tester.tap(find.byKey(const Key('leaveOpenArchive')));
      await tester.pumpAndSettle();
      expect(find.byType(CircleRetirementScreen), findsOneWidget);
    });

    testWidgets('the owner explanation reads in English', (tester) async {
      final api = _FakeCircleApi(leaveErrorCode: 'ERR_CIRCLE_OWNER_LEAVE');
      await _openDetail(
        tester,
        _app(role: CircleRole.teacher, api: api, direction: TextDirection.ltr),
      );
      await _tapTile(tester, 'leaveCircle');
      await tester.tap(find.byKey(const Key('confirmLeaveCircle')));
      await tester.pumpAndSettle();
      expect(find.text('You own this circle'), findsOneWidget);
      final dialogTexts = tester
          .widgetList<RichText>(find.descendant(
            of: find.byKey(const Key('leaveOwnerDialog')),
            matching: find.byType(RichText),
          ))
          .map((text) => text.text.toPlainText())
          .toList();
      expect(dialogTexts.where(RegExp('[\u0600-\u06FF]').hasMatch), isEmpty);
    });

    testWidgets('a failed leave says so and stays', (tester) async {
      final api = _FakeCircleApi(leaveErrorCode: 'ERR_CONFLICT');
      await _openDetail(tester, _app(role: CircleRole.student, api: api));
      await _tapTile(tester, 'leaveCircle');
      await tester.tap(find.byKey(const Key('confirmLeaveCircle')));
      await tester.pumpAndSettle();

      expect(find.byType(CircleDetailScreen), findsOneWidget);
      expect(find.byKey(const Key('circleMutationError')), findsOneWidget);
    });

    testWidgets('leaving is not offered in an archived circle', (tester) async {
      await _openDetail(
          tester, _app(role: CircleRole.student, isArchived: true));
      expect(find.byKey(const Key('leaveCircle')), findsNothing);
    });

    testWidgets('the leave flow reads in English', (tester) async {
      final api = _FakeCircleApi(leaveErrorCode: 'ERR_CIRCLE_LAST_TEACHER');
      await _openDetail(
        tester,
        _app(role: CircleRole.teacher, api: api, direction: TextDirection.ltr),
      );
      await _tapTile(tester, 'leaveCircle');
      expect(find.text('Leave circle?'), findsOneWidget);
      await tester.tap(find.byKey(const Key('confirmLeaveCircle')));
      await tester.pumpAndSettle();
      final dialogTexts = tester
          .widgetList<RichText>(find.descendant(
            of: find.byKey(const Key('leaveLastTeacherDialog')),
            matching: find.byType(RichText),
          ))
          .map((text) => text.text.toPlainText())
          .toList();
      expect(dialogTexts, isNotEmpty);
      expect(dialogTexts.where(RegExp('[\u0600-\u06FF]').hasMatch), isEmpty);
    });
  });
}
