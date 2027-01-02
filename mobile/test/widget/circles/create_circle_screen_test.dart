import 'dart:ui' show SemanticsAction;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/error_text.dart';
import 'package:halaqaty_mobile/core/identity/identity_provider.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/circles/application/create_circle_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/circles/presentation/create_circle_screen.dart';

class _StubCircleApiClient extends CircleApiClient {
  _StubCircleApiClient({
    this.searchResults = const [],
    this.createdCircle,
  }) : super(Dio());

  bool submitCalled = false;
  final submittedKeys = <String>[];
  CreateCircleRequest? submittedRequest;
  final List<CircleUser> searchResults;
  CircleResponse? createdCircle;
  DioException? createError;

  @override
  Future<CircleResponse> createCircle({
    required String firebaseIdToken,
    required String sessionId,
    required CreateCircleRequest request,
    required String idempotencyKey,
  }) async {
    submittedKeys.add(idempotencyKey);
    submitCalled = true;
    submittedRequest = request;
    if (createError case final error?) throw error;
    return createdCircle ??
        CircleResponse(
          id: 'circle-1',
          name: request.name,
          inviteCode: 'HLQ-7X2K',
          inviteLink: 'https://halaqaty.app/join/HLQ-7X2K',
          createdAt: DateTime.utc(2026),
        );
  }

  @override
  Future<List<CircleUser>> searchUsers({
    required String firebaseIdToken,
    required String sessionId,
    required String query,
  }) async =>
      searchResults;
}

CreateCircleController _controller(
  _StubCircleApiClient apiClient, {
  Future<String?> Function()? loadFirebaseIdToken,
}) {
  return CreateCircleController(
    apiClient: apiClient,
    loadFirebaseIdToken: loadFirebaseIdToken ?? () async => 'firebase-token',
    readAuthState: () => const AuthState(sessionId: 'session-id'),
    logout: () async {},
  );
}

Widget _buildScreen(CreateCircleController controller,
    {TextDirection direction = TextDirection.rtl}) {
  return ProviderScope(
    overrides: [createCircleControllerProvider.overrideWith((_) => controller)],
    child: MaterialApp(
      home: Directionality(
        textDirection: direction,
        child: const CreateCircleScreen(),
      ),
    ),
  );
}

Future<void> _scrollFormToBottom(WidgetTester tester) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pump();
  final verticalScroll = find.byType(Scrollable).first;
  final scrollState = tester.state<ScrollableState>(verticalScroll);
  scrollState.position.jumpTo(scrollState.position.maxScrollExtent);
  await tester.pumpAndSettle();
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await _scrollFormToBottom(tester);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('requires a circle name before submitting', (tester) async {
    final apiClient = _StubCircleApiClient();
    final controller = _controller(apiClient);
    await tester.pumpWidget(_buildScreen(controller));

    await _tapVisible(
      tester,
      find.byKey(const Key('createCircleSubmitButton')),
    );

    expect(find.text('اسم الحلقة مطلوب'), findsOneWidget);
    expect(apiClient.submitCalled, isFalse);
  });

  testWidgets('renders Arabic labels in RTL and submits valid settings',
      (tester) async {
    final apiClient = _StubCircleApiClient();
    final controller = _controller(apiClient);
    await tester.pumpWidget(_buildScreen(controller));

    await tester.enterText(
      find.byKey(const Key('createCircleNameField')),
      'حلقة الحفظ',
    );
    await tester.ensureVisible(
      find.byKey(const Key('createCircleGenderField')),
    );
    await tester.tap(find.byKey(const Key('createCircleGenderField')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('مختلط').last);
    await tester.pumpAndSettle();
    await _tapVisible(
      tester,
      find.byKey(const Key('createCirclePrivateField')),
    );
    await _tapVisible(
      tester,
      find.byKey(const Key('createCircleSubmitButton')),
    );

    expect(find.text('إنشاء حلقة'), findsOneWidget);
    expect(find.text('مختلط'), findsOneWidget);
    expect(find.text('حلقة خاصة'), findsOneWidget);
    expect(apiClient.submitCalled, isTrue);
    expect(apiClient.submittedRequest?.language, 'ar');
    expect(apiClient.submittedRequest?.genderRestriction, 'mixed');
    expect(apiClient.submittedRequest?.isPrivate, isTrue);
  });

  testWidgets('a new circle can need approval to join (ADR-039)',
      (tester) async {
    final apiClient = _StubCircleApiClient();
    await tester.pumpWidget(_buildScreen(_controller(apiClient)));

    await tester.enterText(
        find.byKey(const Key('createCircleNameField')), 'حلقة الحفظ');
    await _tapVisible(
        tester, find.byKey(const Key('createCircleJoinApprovalField')));
    await _tapVisible(
        tester, find.byKey(const Key('createCircleSubmitButton')));

    expect(apiClient.submittedRequest?.toJson()['join_policy'], 'approval');
  });

  testWidgets('capacity starts at 30 and refuses 31 (FR-002)', (tester) async {
    final apiClient = _StubCircleApiClient();
    final controller = _controller(apiClient);
    await tester.pumpWidget(_buildScreen(controller));

    final capacity = find.byKey(const Key('createCircleCapacityField'));
    expect(
      tester
          .widget<EditableText>(find.descendant(
              of: capacity, matching: find.byType(EditableText)))
          .controller
          .text,
      '30',
    );
    await tester.enterText(
        find.byKey(const Key('createCircleNameField')), 'Circle');
    await tester.enterText(capacity, '31');
    await _tapVisible(
      tester,
      find.byKey(const Key('createCircleSubmitButton')),
    );

    expect(find.text('السعة بين 2 و30'), findsOneWidget);
    expect(apiClient.submitCalled, isFalse);
  });

  testWidgets('blocks invalid capacity before submission', (tester) async {
    final apiClient = _StubCircleApiClient();
    final controller = _controller(apiClient);
    await tester.pumpWidget(_buildScreen(controller));

    await tester.enterText(
        find.byKey(const Key('createCircleNameField')), 'Circle');
    await tester.enterText(
      find.byKey(const Key('createCircleCapacityField')),
      '1',
    );
    await _tapVisible(
      tester,
      find.byKey(const Key('createCircleSubmitButton')),
    );

    expect(find.text('السعة بين 2 و30'), findsOneWidget);
    expect(apiClient.submitCalled, isFalse);
  });

  testWidgets('maps server field errors onto the form', (tester) async {
    final apiClient = _StubCircleApiClient()
      ..createError = DioException(
        requestOptions: RequestOptions(path: '/circles'),
        response: Response<Map<String, dynamic>>(
          requestOptions: RequestOptions(path: '/circles'),
          statusCode: 400,
          data: const {
            'error': {
              'message': 'Validation failed',
              'fields': {'name': 'This name is unavailable'},
            },
          },
        ),
      );
    final controller = _controller(apiClient);
    await tester.pumpWidget(_buildScreen(controller));

    await tester.enterText(
      find.byKey(const Key('createCircleNameField')),
      'Circle',
    );
    await _tapVisible(
      tester,
      find.byKey(const Key('createCircleSubmitButton')),
    );

    expect(find.text('اسم الحلقة من حرفين إلى 100 حرف.'), findsOneWidget);
  });

  testWidgets(
      'keeps teacher assignment optional and permits supervisor selection',
      (tester) async {
    final apiClient = _StubCircleApiClient(
      searchResults: const [CircleUser(id: 'teacher-1', displayName: 'Aisha')],
    );
    final controller = _controller(apiClient);
    await tester.pumpWidget(_buildScreen(controller));

    await tester.enterText(
        find.byKey(const Key('createCircleUserSearchField')), 'Ai');
    await tester.pump();
    expect(find.text('معلّم'), findsNothing);
    await tester.tap(find.text('مشرف'));
    await tester.enterText(
        find.byKey(const Key('createCircleNameField')), 'Circle');
    await _tapVisible(
      tester,
      find.byKey(const Key('createCircleSubmitButton')),
    );

    expect(apiClient.submittedRequest?.backupSupervisorUserId, 'teacher-1');
  });

  for (final rtl in [false, true]) {
    testWidgets('supervisor choices identify their person ($rtl)',
        (tester) async {
      final semantics = tester.ensureSemantics();
      final api = _StubCircleApiClient(searchResults: const [
        CircleUser(id: 'u1', displayName: 'Aisha'),
        CircleUser(id: 'u2', displayName: 'Salma'),
      ]);
      await tester.pumpWidget(_buildScreen(_controller(api),
          direction: rtl ? TextDirection.rtl : TextDirection.ltr));
      await tester.enterText(
          find.byKey(const Key('createCircleUserSearchField')), 'Ai');
      await tester.pump();
      expect(
          find.bySemanticsLabel(
              rtl ? 'اختيار Aisha مشرفاً' : 'Select Aisha as supervisor'),
          findsOneWidget);
      final second = find.bySemanticsLabel(
          rtl ? 'اختيار Salma مشرفاً' : 'Select Salma as supervisor');
      expect(second, findsOneWidget);
      expect(
          tester
              .getSemantics(second)
              .getSemanticsData()
              .hasAction(SemanticsAction.tap),
          isTrue);
      final node = tester.getSemantics(second);
      node.owner!.performAction(node.id, SemanticsAction.tap);
      await tester.pump();
      expect(
          find.text(rtl ? 'مشرف: Salma' : 'Supervisor: Salma'), findsOneWidget);
      semantics.dispose();
    });
  }

  testWidgets('shows the invite link after creation', (tester) async {
    final apiClient = _StubCircleApiClient(
      createdCircle: CircleResponse(
        id: 'circle-1',
        name: 'Circle',
        inviteCode: 'HLQ-7X2K',
        inviteLink: 'https://halaqaty.app/join/HLQ-7X2K',
        createdAt: DateTime.utc(2026),
      ),
    );
    final controller = _controller(apiClient);
    await tester.pumpWidget(_buildScreen(controller));

    await tester.enterText(
        find.byKey(const Key('createCircleNameField')), 'Circle');
    await _tapVisible(
      tester,
      find.byKey(const Key('createCircleSubmitButton')),
    );

    expect(find.text('تم إنشاء الحلقة'), findsOneWidget);
    expect(find.text('https://halaqaty.app/join/HLQ-7X2K'), findsOneWidget);
    expect(find.text('نسخ رابط الدعوة'), findsOneWidget);
  });

  test('failed retry clears the previous circle result', () async {
    final apiClient = _StubCircleApiClient();
    final controller = _controller(apiClient);

    expect(
      await controller.create(const CreateCircleRequest(name: 'First')),
      isTrue,
    );
    apiClient.createError = DioException(
      requestOptions: RequestOptions(path: '/circles'),
    );

    expect(
      await controller.create(const CreateCircleRequest(name: 'Second')),
      isFalse,
    );
    expect(controller.state.circle, isNull);
  });

  test('one circle keeps one key until the server answers', () async {
    final apiClient = _StubCircleApiClient();
    final controller = _controller(apiClient);
    DioException failure([int? status]) {
      final options = RequestOptions(path: '/circles');
      return DioException(
        requestOptions: options,
        response: status == null
            ? null
            : Response<void>(requestOptions: options, statusCode: status),
      );
    }

    Future<String> keyOf(String name, [DioException? error]) async {
      apiClient.createError = error;
      await controller.create(CreateCircleRequest(name: name));
      return apiClient.submittedKeys.last;
    }

    final first = await keyOf('Fajr', failure());
    expect(await keyOf('Fajr', failure(429)), first,
        reason: 'the earlier request may still have made the circle');
    expect(await keyOf('Fajr'), first);
    final second = await keyOf('Fajr', failure());
    expect(second, isNot(first), reason: 'an answered action has ended');
    final other = await keyOf('Asr', failure(409));
    expect(other, isNot(second));
    expect(await keyOf('Asr'), isNot(other), reason: '409 refuses the key');
  });

  test('user search handles a token that cannot be renewed', () async {
    final controller = _controller(
      _StubCircleApiClient(),
      loadFirebaseIdToken: () async => throw const IdentityFailure(
        IdentityFailureKind.unknown,
      ),
    );

    expect(await controller.searchUsers('Ai'), isEmpty);
    expect(controller.state.errorMessage, unknownErrorKey);
  });
}
