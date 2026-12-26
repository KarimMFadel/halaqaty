import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_detail_screen.dart';
import 'package:integration_test/integration_test.dart';
import '../test/helpers/halaqaty_test_app.dart';

const _circleID = 'circle-1';
const _teacherID = 'teacher-1';
const _link = 'https://halaqaty.app/join/HLQ-7X2K';

/// A circle with two accepted teachers; the signed-in one is not the owner
/// (OQ-006), so it may leave.
class _MembershipFlowApiClient extends CircleApiClient {
  _MembershipFlowApiClient() : super(Dio());

  String name = 'حلقة النور';
  int capacity = 30;
  bool left = false;

  @override
  Future<CircleResponse> getCircle({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
  }) async =>
      CircleResponse(
        id: circleId,
        name: name,
        inviteCode: 'HLQ-7X2K',
        inviteLink: _link,
        maxCapacity: capacity,
        createdAt: DateTime.utc(2026, 8, 1),
      );

  @override
  Future<List<CircleMember>> listCircleMembers({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
  }) async =>
      [
        for (final id in [_teacherID, 'teacher-2'])
          CircleMember(
            userId: id,
            displayName: id,
            role: CircleRole.teacher,
            joinedAt: DateTime.utc(2026, 8, 1),
          ),
      ];

  @override
  Future<CircleResponse> updateCircle({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
    required UpdateCircleRequest request,
  }) async {
    name = request.name;
    capacity = request.maxCapacity;
    return getCircle(
      firebaseIdToken: firebaseIdToken,
      sessionId: sessionId,
      circleId: circleId,
    );
  }

  @override
  Future<void> leaveCircle({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
  }) async {
    left = true;
  }
}

Future<void> _tapTile(WidgetTester tester, String key) async {
  final tile = find.byKey(Key(key));
  await tester.scrollUntilVisible(
    tile,
    250,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  await tester.tap(tile);
  await tester.pumpAndSettle();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
      'Circle membership flow: share the link, edit the circle, then leave',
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

    final apiClient = _MembershipFlowApiClient();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          circleApiClientProvider.overrideWithValue(apiClient),
          circleCredentialsProvider.overrideWith(
            (_) => () => Future.value((token: 'token', sessionId: 'session')),
          ),
        ],
        child: HalaqatyTestApp(
          builder: (_, child) =>
              Directionality(textDirection: TextDirection.rtl, child: child!),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  key: const Key('openCircle'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const CircleDetailScreen(
                        circleId: _circleID,
                        currentUserId: _teacherID,
                      ),
                    ),
                  ),
                  child: const Text('الحلقة'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('openCircle')));
    await tester.pumpAndSettle();

    await _tapTile(tester, 'shareCircleLink');
    expect(copied, _link);
    // Let the "link copied" message expire so it cannot cover the form.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await _tapTile(tester, 'openCircleEdit');
    await tester.enterText(
        find.byKey(const Key('editCircleNameField')), 'حلقة الفجر');
    await tester.enterText(
        find.byKey(const Key('editCircleCapacityField')), '25');
    await tester.ensureVisible(find.byKey(const Key('editCircleSaveButton')));
    await tester.tap(find.byKey(const Key('editCircleSaveButton')));
    await tester.pumpAndSettle();
    expect(apiClient.capacity, 25);
    await tester.scrollUntilVisible(
      find.byKey(const Key('circleIdentityHeader')),
      -250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('حلقة الفجر'), findsOneWidget);

    await _tapTile(tester, 'leaveCircle');
    await tester.tap(find.byKey(const Key('confirmLeaveCircle')));
    await tester.pumpAndSettle();
    expect(apiClient.left, isTrue);
    expect(find.byType(CircleDetailScreen), findsNothing);
    expect(find.byKey(const Key('openCircle')), findsOneWidget);
  });
}
